// sms-inbound: the URL an SMS company forwards replies to, /functions/v1/sms-inbound/<token>
// (§1.25.5). Accepts JSON or a form post, at most 2 KB; reads the sender, the text and the
// provider's message id under the names gateways commonly use; hands them to inbound_receive(),
// which checks the token, stores the message once and applies STOP / START words. Never echoes data.

export type Env = { SUPABASE_URL?: string; SUPABASE_SERVICE_ROLE_KEY?: string };
export type Deps = { env: Env; fetch: typeof fetch };

const MAX_BYTES = 2048;
const FROM = ['from', 'msisdn', 'sender', 'mobile', 'phone', 'source_addr'];
const TEXT = ['text', 'message', 'body', 'sms', 'content', 'msg'];
const ID = ['id', 'message_id', 'messageId', 'msg_id', 'sms_id', 'provider_msg_id'];

function pick(fields: Record<string, string>, names: string[]): string | undefined {
  for (const n of names) {
    const v = fields[n] ?? fields[n.toLowerCase()];
    if (typeof v === 'string' && v.length > 0) return v;
    if (typeof v === 'number') return String(v);
  }
  return undefined;
}

async function readFields(req: Request): Promise<Record<string, string> | null> {
  const raw = new Uint8Array(await req.arrayBuffer());
  if (raw.length > MAX_BYTES) return null;
  const text = new TextDecoder().decode(raw);
  const type = req.headers.get('content-type') ?? '';
  if (type.includes('json')) {
    try {
      const parsed = JSON.parse(text);
      return typeof parsed === 'object' && parsed !== null ? parsed : null;
    } catch {
      return null;
    }
  }
  const params = new URLSearchParams(text || new URL(req.url).search);
  return Object.fromEntries(params.entries());
}

const plain = (status: number) => new Response(status === 200 ? 'ok' : 'no', { status });

export async function handle(req: Request, deps: Deps): Promise<Response> {
  if (req.method !== 'POST' && req.method !== 'GET') return plain(405);
  const token = new URL(req.url).pathname.split('/').filter(Boolean).pop() ?? '';
  if (!/^[A-Za-z0-9_-]{16,64}$/.test(token)) return plain(404);
  const fields = req.method === 'GET'
    ? Object.fromEntries(new URL(req.url).searchParams.entries())
    : await readFields(req);
  if (!fields) return plain(413);
  const from = pick(fields, FROM);
  const body = pick(fields, TEXT) ?? '';
  // without an id from the provider, the same reply could be counted twice; derive one
  const id = pick(fields, ID) ?? `${from}:${body}:${new Date().toISOString().slice(0, 16)}`;
  if (!from) return plain(400);
  const res = await deps.fetch(`${deps.env.SUPABASE_URL}/rest/v1/rpc/inbound_receive`, {
    method: 'POST',
    headers: {
      apikey: deps.env.SUPABASE_SERVICE_ROLE_KEY!,
      authorization: `Bearer ${deps.env.SUPABASE_SERVICE_ROLE_KEY}`,
      'content-type': 'application/json',
    },
    body: JSON.stringify({
      p_token: token,
      p_channel: 'sms',
      p_from: from,
      p_body: body.slice(0, 1000),
      p_provider_msg_id: id.slice(0, 200),
    }),
  });
  if (res.status === 401 || res.status === 403) return plain(404);
  if (!res.ok) return plain(res.status === 429 ? 429 : 502);
  await res.body?.cancel();
  // the confirmation SMS is queued in message_ledger; the SMS adapter (§5.5) sends it
  return plain(200);
}
