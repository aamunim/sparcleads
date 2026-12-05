// lead-api: POST /functions/v1/lead-api with an institution's API key (§8.3). The key goes in
// "Authorization: Bearer atk_…" or "X-Api-Key". The body is JSON (or a form post) of at most 8 KB:
// name, phone (required), email, area, course (name), source (key), note, external_id.
// api_lead_create() checks the key, the rate limit and the fields, and finds duplicates by phone.

export type Env = { SUPABASE_URL?: string; SUPABASE_SERVICE_ROLE_KEY?: string };
export type Deps = { env: Env; fetch: typeof fetch };

const MAX_BYTES = 8192;
const FIELDS = ['name', 'phone', 'email', 'area', 'course', 'source', 'note', 'external_id'];
const CORS = {
  'access-control-allow-origin': '*',
  'access-control-allow-headers': 'authorization, x-api-key, content-type',
  'access-control-allow-methods': 'POST, OPTIONS',
};

const reply = (status: number, body: Record<string, unknown>) =>
  Response.json(body, { status, headers: CORS });

export function keyFrom(req: Request): string | null {
  const auth = req.headers.get('authorization') ?? '';
  const key = auth.toLowerCase().startsWith('bearer ')
    ? auth.slice(7).trim()
    : req.headers.get('x-api-key')?.trim();
  return key && /^atk_[A-Za-z0-9_-]{20,80}$/.test(key) ? key : null;
}

export async function readLead(req: Request): Promise<Record<string, string> | null> {
  const raw = new Uint8Array(await req.arrayBuffer());
  if (raw.length > MAX_BYTES) return null;
  const text = new TextDecoder().decode(raw);
  let fields: Record<string, unknown>;
  if ((req.headers.get('content-type') ?? '').includes('json')) {
    try {
      const parsed = JSON.parse(text);
      if (typeof parsed !== 'object' || parsed === null || Array.isArray(parsed)) return null;
      fields = parsed;
    } catch {
      return null;
    }
  } else {
    fields = Object.fromEntries(new URLSearchParams(text).entries());
  }
  const out: Record<string, string> = {};
  for (const f of FIELDS) {
    const v = fields[f];
    if (typeof v === 'string' || typeof v === 'number') {
      out[f] = String(v).slice(0, f === 'note' ? 5000 : 200);
    }
  }
  return out;
}

// Database error codes to HTTP: bad key, too many, bad field, plan limit.
const STATUS: Record<string, number> = { '28000': 401, '54000': 429, '22023': 422, P0001: 409 };

export async function handle(req: Request, deps: Deps): Promise<Response> {
  if (req.method === 'OPTIONS') return new Response(null, { status: 204, headers: CORS });
  if (req.method !== 'POST') return reply(405, { error: 'Use POST.' });
  const key = keyFrom(req);
  if (!key) return reply(401, { error: 'Missing or malformed API key.' });
  const lead = await readLead(req);
  if (!lead) return reply(413, { error: 'Send a JSON object of at most 8 KB.' });
  if (!lead.phone) return reply(422, { error: 'phone is required.' });
  const res = await deps.fetch(`${deps.env.SUPABASE_URL}/rest/v1/rpc/api_lead_create`, {
    method: 'POST',
    headers: {
      apikey: deps.env.SUPABASE_SERVICE_ROLE_KEY!,
      authorization: `Bearer ${deps.env.SUPABASE_SERVICE_ROLE_KEY}`,
      'content-type': 'application/json',
    },
    body: JSON.stringify({ p_key: key, p_lead: lead }),
  });
  const body = await res.json().catch(() => null);
  if (res.ok && body && typeof body === 'object') {
    return reply(body.duplicate ? 200 : 201, { id: body.id, duplicate: !!body.duplicate });
  }
  const status = STATUS[String(body?.code ?? '')];
  if (status) return reply(status, { error: String(body?.message ?? 'Refused.') });
  return reply(502, { error: 'Try again later.' });
}
