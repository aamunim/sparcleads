// email-domain: Settings → Email → "Check the domain" (D367). The app posts {id} of an email account with the
// person's own token; email_admin_get() decides whether they may, and gives the account. The public DNS records of
// the sender's domain are then read over HTTPS, and the answer says which of SPF, DKIM and DMARC are there.
// Nothing is stored or changed. A name nobody can guess (a DKIM selector) is "unknown", never "missing".
// Once a day the database wakes it with the shared secret (D380): then the domains of all senders in use are read
// and email_domain_result() keeps what was found and tells the admins when a record is gone.

export type Env = {
  SUPABASE_URL?: string;
  SUPABASE_ANON_KEY?: string;
  SUPABASE_SERVICE_ROLE_KEY?: string;
  PUSH_SEND_SECRET?: string;
};
export type Deps = {
  env: Env;
  fetch: typeof fetch;
  defer?: (work: Promise<unknown>) => void;
};
export type State = 'ok' | 'missing' | 'unknown' | 'double';
export type Check = { key: 'spf' | 'dkim' | 'dmarc'; state: State; host: string; found?: string };
type Txt = (name: string) => Promise<string[]>;

const reply = (status: number, body: unknown) => Response.json(body, { status });

// Mailbox companies: their records are theirs, so nobody else may send for these addresses.
const MAILBOX =
  /^(gmail|googlemail|yahoo|ymail|rocketmail|hotmail|outlook|live|msn|icloud|me|aol|proton|protonmail|gmx|mail|yandex|zoho)\.(com|net|me|co\.[a-z]{2}|[a-z]{2})$/;
const DOMAIN = /^(?=.{4,253}$)([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z][a-z0-9-]{0,61}[a-z0-9]$/;
// Usual selector names of mailbox hosts: Google, Microsoft, Zoho, cPanel and others.
const SELECTORS = [
  'google',
  'selector1',
  'selector2',
  'default',
  'zoho',
  'zmail',
  'mail',
  'dkim',
  'k1',
  's1',
];

export function domainOf(address: unknown): string | null {
  const d = String(address ?? '').split('@').at(-1)!.trim().toLowerCase();
  return DOMAIN.test(d) ? d : null;
}

/** Long texts come as several quoted pieces. */
export const unquote = (s: string) => s.trim().replace(/^"|"$/g, '').replace(/"\s*"/g, '');

/** TXT records through DNS over HTTPS. A name that does not exist has none; any other failure throws. */
export function reader(get: typeof fetch): Txt {
  return async (name) => {
    const res = await get(
      `https://dns.google/resolve?${new URLSearchParams({ name, type: 'TXT' })}`,
      { headers: { accept: 'application/json' }, signal: AbortSignal.timeout(8000) },
    );
    if (!res.ok) throw new Error('dns');
    const body = await res.json() as { Status?: number; Answer?: { type: number; data: string }[] };
    if (body.Status === 3) return [];
    if (body.Status !== 0) throw new Error('dns');
    return (body.Answer ?? []).filter((a) => a.type === 16).map((a) => unquote(a.data));
  };
}

const isSpf = (t: string) => /^v=spf1(\s|$)/i.test(t);
// An empty p= is a key that was taken back.
const isKey = (t: string) => /(^|;)\s*p=[a-z0-9+/]{20}/i.test(t);

async function spf(kind: string, domain: string, txt: Txt): Promise<Check> {
  const at = async (host: string) => (await txt(host)).filter(isSpf);
  const root = await at(domain);
  // Two SPF records on one name make both invalid.
  if (root.length > 1) return { key: 'spf', state: 'double', host: domain };
  const is = (word: string) => root.find((r) => r.toLowerCase().includes(word));
  if (kind === 'resend') {
    const host = `send.${domain}`;
    const found = (await at(host)).find((r) => /amazonses\.com/i.test(r)) ?? is('amazonses.com');
    return { key: 'spf', state: found ? 'ok' : 'missing', host, found };
  }
  // SendGrid and Postmark send from a return address of their own, so the domain may well do without.
  if (kind === 'sendgrid' || kind === 'postmark') {
    const found = is(kind === 'sendgrid' ? 'sendgrid.net' : 'mtasv.net');
    return { key: 'spf', state: found ? 'ok' : 'unknown', host: domain, found };
  }
  return { key: 'spf', state: root.length ? 'ok' : 'missing', host: domain, found: root[0] };
}

async function dkim(kind: string, domain: string, txt: Txt): Promise<Check> {
  const names = kind === 'resend' ? ['resend'] : kind === 'sendgrid' ? ['s1'] : SELECTORS;
  // Postmark's selector has a date in it
  const hosts = kind === 'postmark' ? [] : names.map((n) => `${n}._domainkey.${domain}`);
  const has = await Promise.all(hosts.map(async (h) => (await txt(h)).some(isKey)));
  const i = has.indexOf(true);
  if (i >= 0) return { key: 'dkim', state: 'ok', host: hosts[i] };
  const sure = kind === 'resend' || kind === 'sendgrid';
  return {
    key: 'dkim',
    state: sure ? 'missing' : 'unknown',
    host: sure ? hosts[0] : `…._domainkey.${domain}`,
  };
}

/** A subdomain without its own DMARC record follows the domain above it. */
async function dmarc(domain: string, txt: Txt): Promise<Check> {
  const parts = domain.split('.');
  for (let i = 0; i <= parts.length - 2; i++) {
    const host = `_dmarc.${parts.slice(i).join('.')}`;
    const found = (await txt(host)).find((t) => /^v=dmarc1/i.test(t));
    if (found) return { key: 'dmarc', state: 'ok', host, found };
  }
  return { key: 'dmarc', state: 'missing', host: `_dmarc.${domain}` };
}

export async function check(kind: string, domain: string, txt: Txt) {
  if (MAILBOX.test(domain)) return { domain, mailbox: true, checks: [] };
  return {
    domain,
    mailbox: false,
    checks: await Promise.all([
      spf(kind, domain, txt),
      dkim(kind, domain, txt),
      dmarc(domain, txt),
    ]),
  };
}

function sameSecret(a: string, b: string): boolean {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
}

/** Reads the domain of every sender whose turn it is. One that cannot be read now is left for the next round. */
export async function daily(deps: Deps): Promise<number> {
  const key = deps.env.SUPABASE_SERVICE_ROLE_KEY!;
  const rpc = async (name: string, body: unknown) => {
    const res = await deps.fetch(`${deps.env.SUPABASE_URL}/rest/v1/rpc/${name}`, {
      method: 'POST',
      headers: { apikey: key, authorization: `Bearer ${key}`, 'content-type': 'application/json' },
      body: JSON.stringify(body),
    });
    if (!res.ok) throw new Error(`${name} failed: ${res.status}`);
    return await res.json();
  };
  const due = await rpc('email_domain_due', { p_limit: 200 }) as {
    id: string;
    kind: string;
    from_address: string;
  }[];
  const txt = reader(deps.fetch);
  let read = 0;
  for (let i = 0; i < due.length; i += 5) {
    await Promise.all(
      due.slice(i, i + 5).map(async (p) => {
        try {
          const domain = domainOf(p.from_address);
          const found = domain ? (await check(p.kind, domain, txt)).checks : [];
          await rpc('email_domain_result', {
            p_id: p.id,
            p_from_address: p.from_address,
            p_checks: found,
          });
          read++;
        } catch (e) {
          console.error('email-domain', e instanceof Error ? e.message : 'failed');
        }
      }),
    );
  }
  return read;
}

export async function handle(req: Request, deps: Deps): Promise<Response> {
  if (req.method !== 'POST') return reply(405, { error: 'Use POST.' });
  const given = req.headers.get('x-email-secret');
  if (given !== null) {
    const secret = deps.env.PUSH_SEND_SECRET ?? '';
    if (!secret || !sameSecret(given, secret)) return reply(401, { error: 'unauthorized' });
    const work = daily(deps).catch((e) =>
      console.error('email-domain', e instanceof Error ? e.message : 'failed')
    );
    if (deps.defer) deps.defer(work);
    else await work;
    return reply(202, { ok: true });
  }
  const auth = req.headers.get('authorization') ?? '';
  if (!/^bearer .{20,}/i.test(auth)) return reply(401, { error: 'Sign in first.' });
  const body = await req.json().catch(() => null) as { id?: unknown } | null;
  const res = await deps.fetch(`${deps.env.SUPABASE_URL}/rest/v1/rpc/email_admin_get`, {
    method: 'POST',
    headers: {
      apikey: deps.env.SUPABASE_ANON_KEY!,
      authorization: auth,
      'content-type': 'application/json',
    },
    body: '{}',
  });
  const admin = await res.json().catch(() => null);
  if (!res.ok) return reply(403, { error: String(admin?.message ?? 'Not allowed.') });
  const account = (admin?.providers as { id: string; kind: string; from_address: string }[] ?? [])
    .find((p) => p.id === body?.id);
  const domain = domainOf(account?.from_address);
  if (!account || !domain) return reply(404, { error: 'Email account not found.' });
  try {
    return reply(200, await check(account.kind, domain, reader(deps.fetch)));
  } catch {
    return reply(502, { error: 'dns' });
  }
}
