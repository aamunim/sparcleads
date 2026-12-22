import { assert, assertEquals } from 'jsr:@std/assert@1';
import { compose, type Deps, handle, type Job, send, withFiles, work } from './handler.ts';
import { dotStuff } from './smtp.ts';

/** A pretend mail server: answers each line with the next of its replies. */
function server(answers: string[]) {
  const got: string[] = [];
  let out = answers.shift() + '\r\n';
  let wake: (() => void) | undefined;
  let data = false;
  const conn = {
    async read(p: Uint8Array) {
      while (!out) await new Promise<void>((r) => (wake = r));
      const b = new TextEncoder().encode(out).slice(0, p.length);
      p.set(b);
      out = '';
      return b.length;
    },
    write(p: Uint8Array) {
      const text = new TextDecoder().decode(p);
      got.push(text);
      if (!data || text.endsWith('\r\n.\r\n')) {
        out += (answers.shift() ?? '221 bye') + '\r\n';
        data = text === 'DATA\r\n';
        wake?.();
      }
      return Promise.resolve(p.length);
    },
    close() {},
  };
  return { conn, got };
}

const smtpJob = (over: Partial<Job> = {}): Job => ({
  id: 1,
  files: [],
  request: {
    kind: 'smtp',
    host: 'smtp.example.org',
    port: 465,
    user: 'office@example.org',
    password: 'pw',
    mail: {
      from: { name: 'কলেজ "এক"', address: 'office@example.org' },
      to: 'rahim@example.com',
      subject: 'ভর্তি\r\nBcc: x@evil.test',
      text: 'প্রিয় রহিম',
      html: '<p>প্রিয় রহিম</p>',
      unsubscribe: 'https://app.example.org/i/x/stop/t',
    },
  },
  ...over,
});

function deps(over: Partial<Deps> = {}): Deps {
  return {
    env: {
      SUPABASE_URL: 'https://db.test',
      SUPABASE_SERVICE_ROLE_KEY: 'svc',
      PUSH_SEND_SECRET: 's',
    },
    fetch: () => Promise.resolve(new Response('', { status: 404 })),
    connect: () => Promise.reject(new Error('no')),
    now: () => 0,
    defer: () => {},
    ...over,
  };
}

const OK = [
  '220 hi',
  '250-smtp\r\n250 AUTH PLAIN LOGIN',
  '235 in',
  '250 ok',
  '250 ok',
  '354 go',
  '250 queued as 7',
];

Deno.test('an SMTP email signs in, gives the addresses and the message', async () => {
  const s = server([...OK]);
  const r = await send(deps({ connect: () => Promise.resolve(s.conn) }), smtpJob());
  assertEquals(r, { status: 200, content: 'queued as 7' });
  assertEquals(atob(s.got[1].split(' ')[2]), '\0office@example.org\0pw');
  assertEquals(s.got[2], 'MAIL FROM:<office@example.org>\r\n');
  assertEquals(s.got[3], 'RCPT TO:<rahim@example.com>\r\n');
  assert(s.got[5].includes('List-Unsubscribe-Post: List-Unsubscribe=One-Click'));
  assert(!/^Bcc:/mi.test(s.got[5]), 'a subject cannot add a header');
});

Deno.test('a wrong password, a refused address and a busy server', async () => {
  const run = (answers: string[]) => {
    const s = server(answers);
    return send(deps({ connect: () => Promise.resolve(s.conn) }), smtpJob());
  };
  assertEquals((await run([...OK.slice(0, 2), '535 bad'])).status, 401);
  const no = await run([...OK.slice(0, 4), '550 no such user']);
  assertEquals([no.status, no.content], [400, '550 no such user']);
  assertEquals((await run(['421 busy'])).status, 503);
  // it broke off after the message was handed over: not tried again
  const s = server([...OK.slice(0, 6), '']);
  const read = s.conn.read;
  s.conn.read = (p) => s.got.length > 5 ? Promise.resolve(null) as never : read(p);
  const cut = await send(deps({ connect: () => Promise.resolve(s.conn) }), smtpJob());
  assertEquals(cut.status, 400);
  assertEquals((await send(deps(), smtpJob())).status, 503);
});

Deno.test('files are read from storage and go along', async () => {
  const urls: string[] = [];
  let body: Record<string, unknown> = {};
  const d = deps({
    fetch: ((url: string, init?: RequestInit) => {
      urls.push(url);
      if (url.includes('/storage/')) return Promise.resolve(new Response('PDF'));
      body = JSON.parse(String(init?.body));
      return Promise.resolve(Response.json({ id: 'r1' }));
    }) as typeof fetch,
  });
  const file = { bucket: 'email-files', path: 'i1/f1', name: 'ফি.pdf', mime: 'application/pdf' };
  const r = await send(d, {
    id: 2,
    files: [file],
    request: {
      kind: 'resend',
      url: 'https://api.resend.com/emails',
      headers: {},
      body: { to: 'a' },
    },
  });
  assertEquals(r.status, 200);
  assertEquals(urls[0], 'https://db.test/storage/v1/object/email-files/i1/f1');
  assertEquals(body, { to: 'a', attachments: [{ filename: 'ফি.pdf', content: btoa('PDF') }] });
  const loaded = [{ ...file, data: new TextEncoder().encode('PDF') }];
  assert('Attachments' in withFiles('postmark', {}, loaded));
  const j = smtpJob().request;
  assert(j?.kind === 'smtp');
  assert((await compose(j.mail, loaded)).includes(btoa('PDF')));
  assertEquals(
    (await send(deps(), smtpJob({ files: [file] }))).error,
    'An attached file could not be read.',
  );
});

Deno.test('work goes on until nothing waits', async () => {
  const done: unknown[] = [];
  let rounds = 0;
  const d = deps({
    fetch: ((url: string, init?: RequestInit) => {
      if (url.endsWith('email_worker_claim')) {
        return Promise.resolve(
          Response.json(rounds++ ? [] : [{ id: 5, files: [], request: null }]),
        );
      }
      done.push(JSON.parse(String(init?.body)));
      return Promise.resolve(new Response(''));
    }) as typeof fetch,
  });
  assertEquals(await work(d), 1);
  assertEquals(done, [{
    p_id: 5,
    p_status: 400,
    p_content: '',
    p_error: 'No email account in use.',
  }]);
});

Deno.test('only the database may wake it; dots are doubled', () => {
  const req = (s: string) =>
    new Request('https://x/', { method: 'POST', headers: { 'x-email-secret': s } });
  assertEquals(handle(req('no'), deps()).status, 401);
  assertEquals(handle(req('s'), deps()).status, 202);
  assertEquals(dotStuff('a\n.b\n'), 'a\r\n..b\r\n');
});
