// email-events: the address Resend, SendGrid or Postmark sends what became of an email to,
// /functions/v1/email-events/<token> (§5.6.7, D315). Resend and SendGrid sign their calls: without the
// saved key, or with a wrong signature, nothing is taken. Postmark does not sign, so there the secret
// address alone counts. Opens and clicks (D331) count only where the institution turned them on. The events go to email_events_in(), which only knows emails this institution sent.

export type Env = { SUPABASE_URL?: string; SUPABASE_SERVICE_ROLE_KEY?: string };
export type Deps = { env: Env; fetch: typeof fetch; now: () => number };

export type Event = {
  id?: string;
  ref?: string;
  mid?: string;
  email: string;
  kind:
    | 'delivered'
    | 'delayed'
    | 'soft'
    | 'hard'
    | 'dropped'
    | 'complaint'
    | 'opened'
    | 'clicked';
  note?: string;
};

const MAX_BYTES = 2_000_000;
type Row = Record<string, unknown>;
const text = (v: unknown, max = 200): string | undefined =>
  typeof v === 'string' && v ? v.slice(0, max) : typeof v === 'number' ? String(v) : undefined;
const row = (v: unknown): Row => (typeof v === 'object' && v !== null ? v as Row : {});

const fromB64 = (s: string): Uint8Array<ArrayBuffer> =>
  Uint8Array.from(atob(s), (c) => c.charCodeAt(0));
const enc = new TextEncoder();

/** Resend signs through Svix: HMAC-SHA256 of "id.time.body", one or more "v1,<base64>". */
export async function resendSigned(h: Headers, body: string, key: string, now: number) {
  const id = h.get('svix-id');
  const at = h.get('svix-timestamp');
  if (!id || !at || !(Math.abs(now / 1000 - Number(at)) < 300)) return false;
  const k = await crypto.subtle.importKey(
    'raw',
    fromB64(key.replace(/^whsec_/, '')),
    { name: 'HMAC', hash: 'SHA-256' },
    false,
    ['verify'],
  );
  for (const part of (h.get('svix-signature') ?? '').split(' ').slice(0, 5)) {
    const [v, sig] = part.split(',');
    if (v !== 'v1' || !sig) continue;
    if (await crypto.subtle.verify('HMAC', k, fromB64(sig), enc.encode(`${id}.${at}.${body}`))) {
      return true;
    }
  }
  return false;
}

/** An ECDSA signature in DER form as the 64 bytes WebCrypto wants. */
export function derToRaw(der: Uint8Array): Uint8Array<ArrayBuffer> {
  const out = new Uint8Array(64);
  let at = 2;
  for (const end of [32, 64]) {
    if (der[at] !== 2) throw new Error('not a signature');
    let part = der.subarray(at + 2, at + 2 + der[at + 1]);
    at += 2 + der[at + 1];
    while (part.length > 32 && part[0] === 0) part = part.subarray(1);
    if (part.length > 32) throw new Error('not a signature');
    out.set(part, end - part.length);
  }
  return out;
}

/** SendGrid signs "time + body" with ECDSA P-256; the saved key is its public one. */
export async function sendgridSigned(h: Headers, body: string, key: string) {
  const sig = h.get('x-twilio-email-event-webhook-signature');
  const at = h.get('x-twilio-email-event-webhook-timestamp');
  if (!sig || !at) return false;
  const pem = key.replace(/-----[^-]+-----|\s+/g, '');
  const k = await crypto.subtle.importKey(
    'spki',
    fromB64(pem),
    { name: 'ECDSA', namedCurve: 'P-256' },
    false,
    ['verify'],
  );
  return crypto.subtle.verify(
    { name: 'ECDSA', hash: 'SHA-256' },
    k,
    derToRaw(fromB64(sig)),
    enc.encode(at + body),
  );
}

export function resendEvents(p: unknown, id?: string): Event[] {
  const d = row(row(p).data);
  const bounce = row(d.bounce);
  const kind = ({
    'email.delivered': 'delivered',
    'email.delivery_delayed': 'delayed',
    'email.complained': 'complaint',
    'email.bounced': bounce.type === 'Transient' ? 'soft' : 'hard',
    'email.suppressed': 'dropped',
    'email.opened': 'opened',
    'email.clicked': 'clicked',
  } as Record<string, Event['kind']>)[String(row(p).type)];
  if (!kind) return [];
  return (Array.isArray(d.to) ? d.to : [d.to]).filter((e) => typeof e === 'string').map((
    email,
    i,
  ) => ({
    id: id && (i ? `${id}:${i}` : id),
    ref: text(d.email_id),
    email,
    kind,
    note: text(bounce.message),
  }));
}

export function sendgridEvents(p: unknown): Event[] {
  return (Array.isArray(p) ? p : []).map(row).flatMap((e): Event[] => {
    const kind = ({
      delivered: 'delivered',
      deferred: 'delayed',
      bounce: e.type === 'blocked' ? 'soft' : 'hard',
      dropped: 'dropped',
      spamreport: 'complaint',
      // Apple Mail opens every email by itself; that says nothing about the person
      open: e.sg_machine_open === true ? '' : 'opened',
      click: 'clicked',
    } as Record<string, Event['kind'] | ''>)[String(e.event)];
    const email = text(e.email);
    if (!kind || !email) return [];
    return [{
      id: text(e.sg_event_id),
      mid: text(e.mid, 18),
      email,
      kind,
      note: text(e.reason) ?? text(e.response),
    }];
  });
}

export function postmarkEvents(p: unknown): Event[] {
  const e = row(p);
  const type = String(e.Type);
  const kind: Event['kind'] | undefined = e.RecordType === 'Delivery'
    ? 'delivered'
    : e.RecordType === 'SpamComplaint'
    ? 'complaint'
    : e.RecordType === 'Open'
    ? 'opened'
    : e.RecordType === 'Click'
    ? 'clicked'
    : e.RecordType !== 'Bounce'
    ? undefined
    : ['HardBounce', 'BadEmailAddress'].includes(type)
    ? 'hard'
    : ['SpamNotification', 'SpamComplaint'].includes(type)
    ? 'complaint'
    : ['Transient', 'SoftBounce', 'DnsError', 'Blocked', 'Undeliverable', 'SMTPApiError'].includes(
        type,
      )
    ? 'soft'
    : undefined;
  const email = text(e.Recipient) ?? text(e.Email);
  if (!kind || !email) return [];
  const ref = text(e.MessageID);
  return [{
    id: e.ID ? `pm:${e.ID}` : ref && `pm:${ref}:${kind}:${email}`.slice(0, 200),
    ref,
    email,
    kind,
    note: text(e.Description),
  }];
}

const plain = (status: number) => new Response(status === 200 ? 'ok' : 'no', { status });

const rpc = (deps: Deps, name: string, body: Row) =>
  deps.fetch(`${deps.env.SUPABASE_URL}/rest/v1/rpc/${name}`, {
    method: 'POST',
    headers: {
      apikey: deps.env.SUPABASE_SERVICE_ROLE_KEY!,
      authorization: `Bearer ${deps.env.SUPABASE_SERVICE_ROLE_KEY}`,
      'content-type': 'application/json',
    },
    body: JSON.stringify(body),
  });

export async function handle(req: Request, deps: Deps): Promise<Response> {
  if (req.method !== 'POST') return plain(405);
  const token = new URL(req.url).pathname.split('/').filter(Boolean).pop() ?? '';
  if (!/^[A-Za-z0-9]{32}$/.test(token)) return plain(404);
  if (Number(req.headers.get('content-length') ?? 0) > MAX_BYTES) return plain(413);
  const hook = await rpc(deps, 'email_hook', { p_token: token });
  if (!hook.ok) return plain(502);
  const h = await hook.json() as { kind: string; signing_key: string | null } | null;
  if (!h) return plain(404);
  const body = await req.text();
  if (body.length > MAX_BYTES) return plain(413);

  if (h.kind === 'resend' || h.kind === 'sendgrid') {
    const ok = h.signing_key !== null &&
      await (h.kind === 'resend'
        ? resendSigned(req.headers, body, h.signing_key, deps.now())
        : sendgridSigned(req.headers, body, h.signing_key)).catch(() => false);
    if (!ok) return plain(401);
  }
  let parsed: unknown;
  try {
    parsed = JSON.parse(body);
  } catch {
    return plain(400);
  }
  const events = h.kind === 'resend'
    ? resendEvents(parsed, req.headers.get('svix-id') ?? undefined)
    : h.kind === 'sendgrid'
    ? sendgridEvents(parsed)
    : h.kind === 'postmark'
    ? postmarkEvents(parsed)
    : [];
  // an empty list still shows in Settings that the address works
  const res = await rpc(deps, 'email_events_in', { p_token: token, p_events: events });
  await res.body?.cancel();
  return plain(res.ok ? 200 : 502);
}
