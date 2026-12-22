import { assertEquals } from 'jsr:@std/assert@1';
import { type Deps, handle } from './handler.ts';

function fake(answers: Record<string, unknown>) {
  const calls: { path: string; body: Record<string, unknown> }[] = [];
  const deps: Deps = {
    env: { SUPABASE_URL: 'https://db.test', SUPABASE_SERVICE_ROLE_KEY: 'svc' },
    fetch: ((url: string, init: RequestInit) => {
      const path = url.replace('https://db.test', '');
      calls.push({ path, body: JSON.parse(String(init.body)) });
      const a = answers[path];
      return Promise.resolve(a ? Response.json(a) : new Response('', { status: 404 }));
    }) as typeof fetch,
  };
  return { deps, calls };
}

const post = (body: unknown) =>
  new Request('https://x/functions/v1/otp-login', {
    method: 'POST',
    headers: { 'x-forwarded-for': '1.2.3.4, 5.6.7.8' },
    body: JSON.stringify(body),
  });

Deno.test('send passes the phone and the address, and answers with the wait only', async () => {
  const f = fake({ '/rest/v1/rpc/otp_login_start': { ok: true, wait: 30 } });
  const res = await handle(post({ action: 'send', phone: '01300000001' }), f.deps);
  assertEquals(await res.json(), { ok: true, wait: 30 });
  assertEquals(f.calls[0].body, { p_phone: '01300000001', p_ip: '1.2.3.4' });
});

Deno.test('a right code gives a session of that account', async () => {
  const f = fake({
    '/rest/v1/rpc/otp_login_check': { ok: true, user_id: 'u1', email: 'a@test.invalid' },
    '/auth/v1/admin/generate_link': { hashed_token: 'h1' },
    '/auth/v1/verify': { access_token: 'at', refresh_token: 'rt', user: { id: 'u1' } },
  });
  const res = await handle(
    post({ action: 'verify', phone: '01300000001', code: '123456' }),
    f.deps,
  );
  assertEquals((await res.json()).session.access_token, 'at');
  assertEquals(f.calls[2].body, { type: 'magiclink', token_hash: 'h1' });
});

Deno.test('a wrong code never reaches Auth, and an account mismatch gives nothing', async () => {
  const bad = fake({ '/rest/v1/rpc/otp_login_check': { ok: false, error: 'wrong' } });
  const res = await handle(post({ action: 'verify', phone: '01300000001', code: '1' }), bad.deps);
  assertEquals(await res.json(), { ok: false, error: 'wrong' });
  assertEquals(bad.calls.length, 1);
  const other = fake({
    '/rest/v1/rpc/otp_login_check': { ok: true, user_id: 'u1', email: 'a@test.invalid' },
    '/auth/v1/admin/generate_link': { hashed_token: 'h1' },
    '/auth/v1/verify': { access_token: 'at', user: { id: 'u2' } },
  });
  const r2 = await handle(
    post({ action: 'verify', phone: '01300000001', code: '123456' }),
    other.deps,
  );
  assertEquals(r2.status, 502);
});

Deno.test('a body that is not JSON, or has no phone, is refused', async () => {
  const f = fake({});
  const res = await handle(new Request('https://x/', { method: 'POST', body: 'hi' }), f.deps);
  assertEquals(res.status, 400);
  assertEquals((await handle(post({ action: 'send' }), f.deps)).status, 400);
  assertEquals(f.calls.length, 0);
});
