// A small SMTP sender over TLS from the first byte (port 465): sign in, one message, quit. Supabase's
// Edge Functions cannot open ports 25 and 587, so STARTTLS is not offered (D314).

export type Conn = {
  read(p: Uint8Array): Promise<number | null>;
  write(p: Uint8Array): Promise<number>;
  close(): void;
};
export type Connect = (hostname: string, port: number) => Promise<Conn>;

/** What the server said no with: 4xx may work later, 5xx will not. 0 = no connection or no answer. */
export class SmtpError extends Error {
  constructor(readonly code: number, message: string, readonly auth = false) {
    super(message);
    this.name = 'SmtpError';
  }
}

export type Account = { host: string; port: number; user: string; password: string };

const enc = new TextEncoder();
const b64 = (s: string) => btoa(String.fromCharCode(...enc.encode(s)));

/** One reply: its code and lines ("250-…" lines go on until "250 …"). */
function replies(conn: Conn): () => Promise<{ code: number; text: string }> {
  let buf = '';
  const dec = new TextDecoder();
  const chunk = new Uint8Array(4096);
  return async () => {
    const lines: string[] = [];
    for (;;) {
      const at = buf.indexOf('\n');
      if (at < 0) {
        const n = await conn.read(chunk);
        if (n === null) throw new SmtpError(0, 'The mail server closed the connection.');
        buf += dec.decode(chunk.subarray(0, n), { stream: true });
        if (buf.length > 65536) throw new SmtpError(0, 'The mail server sent too much.');
        continue;
      }
      const line = buf.slice(0, at).replace(/\r$/, '');
      buf = buf.slice(at + 1);
      lines.push(line.slice(4));
      if (!/^\d{3}-/.test(line)) {
        return { code: Number(line.slice(0, 3)) || 0, text: lines.join(' ') };
      }
    }
  };
}

async function writeAll(conn: Conn, data: Uint8Array): Promise<void> {
  for (let i = 0; i < data.length;) i += await conn.write(data.subarray(i));
}

/** Lines end in CRLF and a line that starts with a dot gets one more. */
export function dotStuff(message: string): string {
  return message.replace(/\r?\n/g, '\r\n').replace(/^\./gm, '..').replace(/(\r\n)?$/, '\r\n');
}

const ADDRESS = /^[^\s<>\r\n]+@[^\s<>\r\n]+$/;

async function talk(
  conn: Conn,
  a: Account,
  from: string,
  to: string[],
  message: string,
  given: () => void,
) {
  const next = replies(conn);
  const say = async (line: string, ok: number[]) => {
    await writeAll(conn, enc.encode(line + '\r\n'));
    const r = await next();
    if (!ok.includes(r.code)) throw new SmtpError(r.code, r.text);
    return r;
  };
  const hello = await next();
  if (hello.code !== 220) throw new SmtpError(hello.code, hello.text);
  const can = (await say('EHLO sparcleads', [250])).text.toUpperCase();
  try {
    if (/AUTH[ =][^\n]*PLAIN/.test(can) || !/AUTH[ =][^\n]*LOGIN/.test(can)) {
      await say(`AUTH PLAIN ${b64(`\0${a.user}\0${a.password}`)}`, [235]);
    } else {
      await say('AUTH LOGIN', [334]);
      await say(b64(a.user), [334]);
      await say(b64(a.password), [235]);
    }
  } catch (e) {
    if (e instanceof SmtpError && e.code >= 500) throw new SmtpError(e.code, e.message, true);
    throw e;
  }
  await say(`MAIL FROM:<${from}>`, [250]);
  for (const t of to) await say(`RCPT TO:<${t}>`, [250, 251]);
  await say('DATA', [354]);
  given();
  const done = await say(dotStuff(message) + '.', [250]);
  await writeAll(conn, enc.encode('QUIT\r\n')).catch(() => {});
  return done.text;
}

/** Sends one message; gives back what the server said. */
export async function sendSmtp(
  connect: Connect,
  a: Account,
  from: string,
  to: string[],
  message: string,
  timeoutMs = 25_000,
): Promise<string> {
  if (![from, ...to].every((x) => ADDRESS.test(x))) throw new SmtpError(550, 'A bad address.');
  let conn: Conn | undefined;
  let over = false;
  let given = false;
  let timer: ReturnType<typeof setTimeout> | undefined;
  const late = new Promise<never>((_, no) => {
    timer = setTimeout(() => no(new SmtpError(0, 'The mail server did not answer.')), timeoutMs);
  });
  const run = async () => {
    try {
      conn = await connect(a.host, a.port);
    } catch {
      throw new SmtpError(0, `No connection to ${a.host}:${a.port}.`);
    }
    // the time-out came first: nothing may be sent any more
    if (over) {
      conn.close();
      throw new SmtpError(0, 'Too late.');
    }
    return await talk(conn, a, from, to, message, () => (given = true));
  };
  const work = run();
  try {
    return await Promise.race([work, late]);
  } catch (e) {
    // the server has the message but did not say so: a second try could send it twice
    if (given && !(e instanceof SmtpError && e.code > 0)) {
      throw new SmtpError(554, 'The mail server did not confirm it. The email may have gone.');
    }
    throw e;
  } finally {
    over = true;
    clearTimeout(timer);
    work.catch(() => {}); // a late failure after the time-out
    try {
      conn?.close();
    } catch { /* already closed */ }
  }
}
