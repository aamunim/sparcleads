import { assertEquals } from 'jsr:@std/assert@1';
import { handle } from './handler.ts';

const env = { SUPABASE_URL: 'https://db.example', SUPABASE_SERVICE_ROLE_KEY: 'service' };
const TOKEN = 'abcdefghijklmnopqrstuvwxyz012345';

function fake(status = 200) {
  const calls: Record<string, string>[] = [];
  const fetcher = ((_input: string | URL | Request, init?: RequestInit) => {
    calls.push(JSON.parse(String(init?.body)));
    return Promise.resolve(Response.json({ action: 'opt_out' }, { status }));
  }) as typeof fetch;
  return { calls, deps: { env, fetch: fetcher } };
}

Deno.test('a form post is passed on with the token', async () => {
  const f = fake();
  const res = await handle(
    new Request(`https://x/functions/v1/sms-inbound/${TOKEN}`, {
      method: 'POST',
      headers: { 'content-type': 'application/x-www-form-urlencoded' },
      body: 'msisdn=8801711000004&text=STOP&message_id=77',
    }),
    f.deps,
  );
  assertEquals(res.status, 200);
  assertEquals(await res.text(), 'ok');
  assertEquals(f.calls[0], {
    p_token: TOKEN,
    p_channel: 'sms',
    p_from: '8801711000004',
    p_body: 'STOP',
    p_provider_msg_id: '77',
  });
});

Deno.test('JSON works too', async () => {
  const f = fake();
  const res = await handle(
    new Request(`https://x/functions/v1/sms-inbound/${TOKEN}`, {
      method: 'POST',
      headers: { 'content-type': 'application/json' },
      body: JSON.stringify({ from: '01711000004', message: 'বন্ধ', id: 'a1' }),
    }),
    f.deps,
  );
  assertEquals(res.status, 200);
  assertEquals(f.calls[0].p_body, 'বন্ধ');
});

Deno.test('a body over 2 KB is refused without calling the database', async () => {
  const f = fake();
  const res = await handle(
    new Request(`https://x/functions/v1/sms-inbound/${TOKEN}`, {
      method: 'POST',
      headers: { 'content-type': 'application/json' },
      body: JSON.stringify({ from: '01711000004', text: 'x'.repeat(3000) }),
    }),
    f.deps,
  );
  assertEquals(res.status, 413);
  assertEquals(f.calls.length, 0);
});

Deno.test('a bad token shape and an unknown token both look like not found', async () => {
  const f = fake(403);
  const bad = await handle(
    new Request('https://x/functions/v1/sms-inbound/x', { method: 'POST' }),
    f.deps,
  );
  assertEquals(bad.status, 404);
  const unknown = await handle(
    new Request(`https://x/functions/v1/sms-inbound/${TOKEN}?from=01711000004&text=STOP`),
    f.deps,
  );
  assertEquals(unknown.status, 404);
  assertEquals(await unknown.text(), 'no');
});

Deno.test('a delivery report goes to its own function', async () => {
  const f = fake();
  const res = await handle(
    new Request(
      `https://x/functions/v1/sms-inbound/report/${TOKEN}?msgid=M-7&status=DELIVRD&msisdn=8801300000004`,
    ),
    f.deps,
  );
  assertEquals(res.status, 200);
  assertEquals(f.calls[0], {
    p_token: TOKEN,
    p_ref: 'M-7',
    p_status: 'DELIVRD',
    p_phone: '8801300000004',
  });
});

Deno.test('a report without a number or a status is refused', async () => {
  const f = fake();
  const res = await handle(
    new Request(`https://x/functions/v1/sms-inbound/report/${TOKEN}?status=DELIVRD`),
    f.deps,
  );
  assertEquals(res.status, 400);
  assertEquals(f.calls.length, 0);
});
