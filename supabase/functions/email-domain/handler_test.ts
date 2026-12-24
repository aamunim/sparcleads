import { assertEquals } from 'jsr:@std/assert@1';
import { check, domainOf, handle, unquote } from './handler.ts';

const KEY = 'k=rsa; p=MIGfMA0GCSqGSIb3DQEBAQUAA4GNADCB';
const dns = (records: Record<string, string[]>) => (name: string) =>
  Promise.resolve(records[name] ?? []);
const states = (r: { checks: { key: string; state: string }[] }) =>
  r.checks.map((c) => `${c.key}:${c.state}`).join(' ');

Deno.test('Resend: its own names decide', async () => {
  const good = {
    'send.school.edu.bd': ['v=spf1 include:amazonses.com ~all'],
    'resend._domainkey.school.edu.bd': [KEY],
    '_dmarc.school.edu.bd': ['v=DMARC1; p=none'],
  };
  assertEquals(
    states(await check('resend', 'school.edu.bd', dns(good))),
    'spf:ok dkim:ok dmarc:ok',
  );
  const none = await check('resend', 'school.edu.bd', dns({ 'school.edu.bd': ['v=spf1 -all'] }));
  assertEquals(states(none), 'spf:missing dkim:missing dmarc:missing');
  assertEquals(none.checks[1].host, 'resend._domainkey.school.edu.bd');
});

Deno.test('what cannot be known is not called missing', async () => {
  assertEquals(
    states(await check('postmark', 'school.org', dns({}))),
    'spf:unknown dkim:unknown dmarc:missing',
  );
  assertEquals(
    states(await check('sendgrid', 'school.org', dns({ 's1._domainkey.school.org': [KEY] }))),
    'spf:unknown dkim:ok dmarc:missing',
  );
  assertEquals(
    states(await check('smtp', 'school.org', dns({ 'school.org': ['v=spf1 mx ~all'] }))),
    'spf:ok dkim:unknown dmarc:missing',
  );
});

Deno.test('two SPF records, a taken-back key and the DMARC of the domain above', async () => {
  const r = await check(
    'smtp',
    'mail.school.org',
    dns({
      'mail.school.org': ['v=spf1 mx ~all', 'v=spf1 a ~all', 'other=1'],
      'google._domainkey.mail.school.org': ['v=DKIM1; p='],
      '_dmarc.school.org': ['v=DMARC1; p=reject'],
    }),
  );
  assertEquals(states(r), 'spf:double dkim:unknown dmarc:ok');
  assertEquals(r.checks[2].host, '_dmarc.school.org');
});

Deno.test("a mailbox company's address has nothing to set", async () => {
  for (const d of ['gmail.com', 'yahoo.co.uk', 'outlook.com']) {
    assertEquals((await check('resend', d, dns({}))).mailbox, true);
  }
  assertEquals((await check('resend', 'mygmail.com', dns({}))).mailbox, false);
});

Deno.test('addresses and long records', () => {
  assertEquals(domainOf('office@School.edu.bd'), 'school.edu.bd');
  assertEquals(domainOf('office@localhost'), null);
  assertEquals(domainOf('a@b.com/?x=1'), null);
  assertEquals(unquote('"v=DKIM1; p=AAA" "BBB"'), 'v=DKIM1; p=AAABBB');
});

const env = { SUPABASE_URL: 'https://db.example', SUPABASE_ANON_KEY: 'anon' };
const ask = (headers: HeadersInit = { authorization: `Bearer ${'t'.repeat(30)}` }) =>
  new Request('https://db.example/functions/v1/email-domain', {
    method: 'POST',
    headers,
    body: JSON.stringify({ id: 'p1' }),
  });
const net = (admin: Response, answer: () => Response) => {
  const calls: { url: string; auth: string | null }[] = [];
  const fetcher = ((url: string | URL | Request, init?: RequestInit) => {
    calls.push({ url: String(url), auth: new Headers(init?.headers).get('authorization') });
    return Promise.resolve(String(url).includes('/rpc/') ? admin : answer());
  }) as typeof fetch;
  return { calls, fetcher };
};
const account = () =>
  Response.json({ providers: [{ id: 'p1', kind: 'smtp', from_address: 'office@school.org' }] });

Deno.test('the person asks with their own token, and DNS gets only the domain', async () => {
  const n = net(account(), () =>
    Response.json({
      Status: 0,
      Answer: [{ type: 5, data: 'x.' }, { type: 16, data: '"v=spf1 mx ~all"' }],
    }));
  const res = await handle(ask(), { env, fetch: n.fetcher });
  assertEquals(res.status, 200);
  assertEquals((await res.json()).checks[0].state, 'ok');
  assertEquals(n.calls[0].auth, `Bearer ${'t'.repeat(30)}`);
  assertEquals(n.calls.slice(1).every((c) => c.auth === null && !c.url.includes('office')), true);
});

Deno.test('no token, no right, no such account, no DNS', async () => {
  const dead = () => new Response('', { status: 500 });
  const run = async (admin: Response, req = ask()) => {
    const res = await handle(req, { env, fetch: net(admin, dead).fetcher });
    return [res.status, (await res.json()).error];
  };
  assertEquals(await run(account(), ask({})), [401, 'Sign in first.']);
  assertEquals(
    await run(Response.json({ message: 'Only admins.' }, { status: 403 })),
    [403, 'Only admins.'],
  );
  assertEquals(await run(Response.json({ providers: [] })), [404, 'Email account not found.']);
  assertEquals(await run(account()), [502, 'dns']);
});

Deno.test('the daily round: only with the secret; a domain that cannot be read is left alone', async () => {
  const saved: { p_id: string; p_checks: { key: string; state: string }[] }[] = [];
  const fetcher = ((input: string, init?: RequestInit) => {
    const url = String(input);
    if (url.endsWith('email_domain_due')) {
      return Promise.resolve(Response.json([
        { id: 'a', kind: 'smtp', from_address: 'office@school.org' },
        { id: 'b', kind: 'smtp', from_address: 'office@broken.org' },
      ]));
    }
    if (url.endsWith('email_domain_result')) {
      saved.push(JSON.parse(String(init?.body)));
      return Promise.resolve(Response.json(0));
    }
    if (url.includes('broken.org')) return Promise.resolve(new Response('', { status: 500 }));
    return Promise.resolve(Response.json({ Status: 3 }));
  }) as typeof fetch;
  const run = async (secret: string) => {
    const req = new Request('https://x/', {
      method: 'POST',
      headers: { 'x-email-secret': secret },
    });
    const full = { ...env, SUPABASE_SERVICE_ROLE_KEY: 'k', PUSH_SEND_SECRET: 's' };
    return (await handle(req, { env: full, fetch: fetcher })).status;
  };
  assertEquals(await run('no'), 401);
  assertEquals(saved.length, 0);
  assertEquals(await run('s'), 202);
  assertEquals(saved.map((r) => r.p_id), ['a']);
  assertEquals(saved[0].p_checks[0].state, 'missing');
});
