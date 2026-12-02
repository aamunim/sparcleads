import { assert, assertEquals } from 'jsr:@std/assert@1';
import { channelFor, clearTokenCache, type Notice } from './fcm.ts';
import { handle } from './handler.ts';

async function serviceAccountJson(): Promise<string> {
  const pair = await crypto.subtle.generateKey(
    {
      name: 'RSASSA-PKCS1-v1_5',
      modulusLength: 2048,
      publicExponent: new Uint8Array([1, 0, 1]),
      hash: 'SHA-256',
    },
    true,
    ['sign', 'verify'],
  );
  const der = new Uint8Array(await crypto.subtle.exportKey('pkcs8', pair.privateKey));
  let s = '';
  for (const b of der) s += String.fromCharCode(b);
  const pem = `-----BEGIN PRIVATE KEY-----\n${btoa(s)}\n-----END PRIVATE KEY-----\n`;
  return JSON.stringify({ client_email: 'push@x.iam', private_key: pem, project_id: 'demo' });
}

const notice: Notice = {
  id: 'n1',
  kind: 'assigned',
  title: 'Omar gave you a lead',
  body: 'Rafi',
  data: { lead_id: 'l1' },
  urgent: false,
  tokens: ['good-token', 'gone-token'],
  badge: 3,
};

function fakeServer() {
  const calls: { url: string; body: string }[] = [];
  let claims = 0;
  const fetcher = ((input: string | URL | Request, init?: RequestInit): Promise<Response> => {
    const url = String(input);
    const body = typeof init?.body === 'string' ? init.body : String(init?.body ?? '');
    calls.push({ url, body });
    const reply = (r: Response) => Promise.resolve(r);
    if (url.includes('oauth2.googleapis.com')) {
      return reply(Response.json({ access_token: 'at-1' }));
    }
    if (url.endsWith('/rpc/push_claim_batch')) {
      return reply(Response.json(claims++ === 0 ? [notice] : []));
    }
    if (url.endsWith('/rpc/push_report')) return reply(Response.json(1));
    if (url.includes('fcm.googleapis.com')) {
      const token = JSON.parse(body).message.token;
      if (token === 'good-token') {
        return reply(Response.json({ name: 'projects/demo/messages/m1' }));
      }
      const gone =
        '{"error":{"status":"NOT_FOUND","details":[{"errorCode":"UNREGISTERED"}],"code":404}}';
      return reply(new Response(gone, { status: 404 }));
    }
    return reply(new Response('unexpected', { status: 500 }));
  }) as typeof fetch;
  return { calls, fetcher };
}

const env = {
  SUPABASE_URL: 'https://db.example',
  SUPABASE_SERVICE_ROLE_KEY: 'service',
  PUSH_SEND_SECRET: 'secret-1',
};

Deno.test('refuses calls without the shared secret', async () => {
  const { fetcher, calls } = fakeServer();
  const res = await handle(new Request('http://x', { method: 'POST' }), {
    env,
    fetch: fetcher,
    now: () => 0,
  });
  assertEquals(res.status, 401);
  assertEquals(calls.length, 0);
});

Deno.test('sends one message per phone and reports ok and gone tokens', async () => {
  clearTokenCache();
  const { fetcher, calls } = fakeServer();
  const res = await handle(
    new Request('http://x', { method: 'POST', headers: { 'x-push-secret': 'secret-1' } }),
    {
      env: { ...env, FCM_SERVICE_ACCOUNT_JSON: await serviceAccountJson() },
      fetch: fetcher,
      now: () => 1_000_000,
    },
  );
  assertEquals(res.status, 200);
  const sends = calls.filter((c) => c.url.includes('fcm.googleapis.com'));
  assertEquals(sends.length, 2);
  const msg = JSON.parse(sends[0].body).message;
  assertEquals(msg.android.notification.channel_id, 'leads');
  assertEquals(msg.android.notification.notification_count, 3);
  assertEquals(msg.data.notification_id, 'n1');
  const report =
    JSON.parse(calls.find((c) => c.url.endsWith('/rpc/push_report'))!.body).p_results[0];
  assertEquals(report.accepted, 1);
  assertEquals(report.failed, 1);
  assertEquals(report.ok_tokens, ['good-token']);
  assertEquals(report.bad_tokens, ['gone-token']);
  assertEquals(report.message_id, 'projects/demo/messages/m1');
  assertEquals(report.retry, false);
});

Deno.test('without an FCM service account the notices are marked as having no push service', async () => {
  const { fetcher, calls } = fakeServer();
  await handle(
    new Request('http://x', { method: 'POST', headers: { 'x-push-secret': 'secret-1' } }),
    { env, fetch: fetcher, now: () => 0 },
  );
  const report =
    JSON.parse(calls.find((c) => c.url.endsWith('/rpc/push_report'))!.body).p_results[0];
  assert(report.no_service);
  assertEquals(calls.filter((c) => c.url.includes('fcm.googleapis.com')).length, 0);
});

Deno.test('channels follow the kind', () => {
  assertEquals(channelFor({ ...notice, kind: 'security' }), 'security');
  assertEquals(channelFor({ ...notice, kind: 'app_update' }), 'system');
  assertEquals(channelFor({ ...notice, urgent: true }), 'urgent');
});
