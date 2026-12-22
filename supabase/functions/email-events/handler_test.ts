import { assertEquals } from 'jsr:@std/assert@1';
import { type Deps, handle, postmarkEvents, resendEvents, sendgridEvents } from './handler.ts';

const TOKEN = 'a'.repeat(32);
const NOW = 1_800_000_000_000;
const b64 = (b: ArrayBuffer | Uint8Array) => btoa(String.fromCharCode(...new Uint8Array(b)));

function deps(hook: unknown) {
  const got: unknown[] = [];
  const d: Deps = {
    env: { SUPABASE_URL: 'https://db.test', SUPABASE_SERVICE_ROLE_KEY: 'svc' },
    now: () => NOW,
    fetch: ((url: string, init?: RequestInit) => {
      if (url.endsWith('/email_hook')) return Promise.resolve(Response.json(hook));
      got.push(JSON.parse(String(init?.body)).p_events);
      return Promise.resolve(Response.json(1));
    }) as typeof fetch,
  };
  return { d, got };
}
const post = (body: string, headers: Record<string, string> = {}) =>
  new Request(`https://x/functions/v1/email-events/${TOKEN}`, { method: 'POST', body, headers });

Deno.test('Resend: a signed call counts, a wrong, old or unsigned one does not', async () => {
  const secret = crypto.getRandomValues(new Uint8Array(24));
  const body = JSON.stringify({
    type: 'email.bounced',
    data: {
      email_id: 'r1',
      to: ['a@example.com'],
      bounce: { type: 'Permanent', message: 'no box' },
    },
  });
  const at = String(NOW / 1000);
  const key = await crypto.subtle.importKey(
    'raw',
    secret,
    { name: 'HMAC', hash: 'SHA-256' },
    false,
    ['sign'],
  );
  const sig = b64(
    await crypto.subtle.sign('HMAC', key, new TextEncoder().encode(`m1.${at}.${body}`)),
  );
  const head = { 'svix-id': 'm1', 'svix-timestamp': at, 'svix-signature': `v1,AAAA v1,${sig}` };
  const { d, got } = deps({ kind: 'resend', signing_key: `whsec_${b64(secret)}` });
  assertEquals((await handle(post(body, head), d)).status, 200);
  assertEquals(got, [[{
    id: 'm1',
    ref: 'r1',
    email: 'a@example.com',
    kind: 'hard',
    note: 'no box',
  }]]);
  assertEquals((await handle(post(body + ' ', head), d)).status, 401);
  assertEquals((await handle(post(body), d)).status, 401);
  assertEquals((await handle(post(body, head), { ...d, now: () => NOW + 900_000 })).status, 401);
  assertEquals(
    (await handle(post(body, head), deps({ kind: 'resend', signing_key: null }).d)).status,
    401,
  );
  assertEquals(got.length, 1);
});

Deno.test('SendGrid: the signature is checked with its public key', async () => {
  const pair = await crypto.subtle.generateKey({ name: 'ECDSA', namedCurve: 'P-256' }, true, [
    'sign',
    'verify',
  ]);
  const body = JSON.stringify([{
    event: 'delivered',
    email: 'a@example.com',
    sg_event_id: 'e1',
    mid: '7',
  }]);
  const raw = new Uint8Array(
    await crypto.subtle.sign(
      { name: 'ECDSA', hash: 'SHA-256' },
      pair.privateKey,
      new TextEncoder().encode('99' + body),
    ),
  );
  const int = (p: Uint8Array) => {
    let q = [...p];
    while (q.length > 1 && q[0] === 0 && q[1] < 128) q = q.slice(1);
    if (q[0] > 127) q = [0, ...q];
    return [2, q.length, ...q];
  };
  const inner = [...int(raw.subarray(0, 32)), ...int(raw.subarray(32))];
  const head = {
    'x-twilio-email-event-webhook-signature': b64(new Uint8Array([48, inner.length, ...inner])),
    'x-twilio-email-event-webhook-timestamp': '99',
  };
  const { d, got } = deps({
    kind: 'sendgrid',
    signing_key: b64(await crypto.subtle.exportKey('spki', pair.publicKey)),
  });
  assertEquals((await handle(post(body, head), d)).status, 200);
  assertEquals((await handle(post('[]', head), d)).status, 401);
  assertEquals(got.length, 1);
});

Deno.test('Postmark counts by its secret address; unknown addresses do not', async () => {
  const { d, got } = deps({ kind: 'postmark', signing_key: null });
  const body = JSON.stringify({
    RecordType: 'Bounce',
    Type: 'HardBounce',
    ID: 5,
    MessageID: 'p1',
    Email: 'a@example.com',
  });
  assertEquals((await handle(post(body), d)).status, 200);
  assertEquals(got.length, 1);
  assertEquals((await handle(post(body), deps(null).d)).status, 404);
  assertEquals((await handle(post('x'), d)).status, 400);
});

Deno.test('what each service calls its events', () => {
  const kinds = (l: { kind: string }[]) => l.map((e) => e.kind);
  const sg = (event: string, type?: string) => ({ event, type, email: 'a@example.com' });
  assertEquals(
    kinds(sendgridEvents([
      sg('bounce', 'bounce'),
      sg('bounce', 'blocked'),
      sg('spamreport'),
      sg('processed'),
      sg('deferred'),
      sg('dropped'),
    ])),
    ['hard', 'soft', 'complaint', 'delayed', 'dropped'],
  );
  const pm = (RecordType: string, Type?: string) =>
    postmarkEvents({ RecordType, Type, Email: 'a@example.com' });
  assertEquals(
    kinds(
      [
        pm('Bounce', 'Transient'),
        pm('SpamComplaint'),
        pm('Bounce', 'AutoResponder'),
        pm('SubscriptionChange'),
      ]
        .flat(),
    ),
    [
      'soft',
      'complaint',
    ],
  );
  assertEquals(
    kinds(
      resendEvents({ type: 'email.bounced', data: { to: ['a'], bounce: { type: 'Transient' } } }),
    ),
    ['soft'],
  );
  assertEquals(resendEvents({ type: 'email.sent', data: { to: ['a'] } }), []);
});

Deno.test('opens and clicks', () => {
  assertEquals(resendEvents({ type: 'email.opened', data: { to: ['a'] } })[0].kind, 'opened');
  assertEquals(resendEvents({ type: 'email.clicked', data: { to: ['a'] } })[0].kind, 'clicked');
  const sg = sendgridEvents([
    { event: 'open', email: 'a', mid: '7' },
    { event: 'open', email: 'b', sg_machine_open: true },
    { event: 'click', email: 'c' },
  ]);
  assertEquals(sg.map((e) => [e.email, e.kind]), [['a', 'opened'], ['c', 'clicked']]);
  const pm = (RecordType: string) =>
    postmarkEvents({ RecordType, MessageID: 'm1', Recipient: 'a@example.com' });
  assertEquals([pm('Open')[0].kind, pm('Click')[0].kind], ['opened', 'clicked']);
  assertEquals(pm('Open')[0].ref, 'm1');
});
