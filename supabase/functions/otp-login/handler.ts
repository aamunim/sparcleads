// otp-login: sign in with a code sent to the mobile (spec §1.4, D313). POST JSON:
//   {"action": "send", "phone"}            → {ok, wait} — the same whether or not the number may sign in
//   {"action": "verify", "phone", "code"}  → {ok, session} — a normal Auth session
// otp_login_start / otp_login_check decide who may, limit the tries and keep only the code's hash. After a
// right code the session comes from Auth itself: an admin sign-in link made and used here, never sent.

export type Env = { SUPABASE_URL?: string; SUPABASE_SERVICE_ROLE_KEY?: string };
export type Deps = { env: Env; fetch: typeof fetch };

const reply = (status: number, body: Record<string, unknown>) =>
  Response.json(body, { status, headers: { 'cache-control': 'no-store' } });

function call(deps: Deps, path: string, body: unknown): Promise<Response> {
  return deps.fetch(`${deps.env.SUPABASE_URL}${path}`, {
    method: 'POST',
    headers: {
      apikey: deps.env.SUPABASE_SERVICE_ROLE_KEY!,
      authorization: `Bearer ${deps.env.SUPABASE_SERVICE_ROLE_KEY}`,
      'content-type': 'application/json',
    },
    body: JSON.stringify(body),
  });
}

type Answer = { ok: boolean; error?: string; wait?: number; user_id?: string; email?: string };

async function rpc(deps: Deps, name: string, body: unknown): Promise<Answer> {
  const res = await call(deps, `/rest/v1/rpc/${name}`, body);
  if (!res.ok) throw new Error(`${name}: ${res.status}`);
  return await res.json();
}

/** A session for this account, straight from Auth. */
async function session(deps: Deps, userId: string, email: string): Promise<unknown> {
  const link = await call(deps, '/auth/v1/admin/generate_link', { type: 'magiclink', email });
  if (!link.ok) throw new Error(`generate_link: ${link.status}`);
  const l = await link.json();
  const hash = l.hashed_token ?? l.properties?.hashed_token;
  const res = await call(deps, '/auth/v1/verify', { type: 'magiclink', token_hash: hash });
  if (!res.ok) throw new Error(`verify: ${res.status}`);
  const s = await res.json();
  if (!s.access_token || s.user?.id !== userId) throw new Error('verify: another account');
  return s;
}

export async function handle(req: Request, deps: Deps): Promise<Response> {
  if (req.method !== 'POST') return reply(405, { ok: false });
  if (!deps.env.SUPABASE_URL || !deps.env.SUPABASE_SERVICE_ROLE_KEY) {
    return reply(500, { ok: false });
  }
  const raw = await req.text();
  let p: Record<string, unknown> | null = null;
  try {
    p = raw.length <= 500 ? JSON.parse(raw) : null;
  } catch {
    // answered below
  }
  const phone = typeof p?.phone === 'string' ? p.phone.slice(0, 20) : '';
  if (!p || !phone) return reply(400, { ok: false, error: 'bad_number' });
  const ip = (req.headers.get('x-forwarded-for') ?? '').split(',')[0].trim().slice(0, 64);
  try {
    if (p.action === 'send') {
      const a = await rpc(deps, 'otp_login_start', { p_phone: phone, p_ip: ip });
      return reply(200, { ok: a.ok, error: a.error, wait: a.wait });
    }
    if (p.action === 'verify') {
      const code = typeof p.code === 'string' ? p.code.slice(0, 20) : '';
      const a = await rpc(deps, 'otp_login_check', { p_phone: phone, p_code: code, p_ip: ip });
      if (!a.ok || !a.user_id || !a.email) return reply(200, { ok: false, error: a.error });
      return reply(200, { ok: true, session: await session(deps, a.user_id, a.email) });
    }
    return reply(400, { ok: false });
  } catch (e) {
    console.error('otp-login failed', e instanceof Error ? e.message : 'unknown');
    return reply(502, { ok: false, error: 'server' });
  }
}
