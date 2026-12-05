'use server';

import { cookies, headers } from 'next/headers';
import { rpcHeaders, rpcUrl } from '@/lib/publicForm';
import { SELF_TOKEN, sessionCookie } from '@/lib/selfService';

type Answer = { ok: boolean; error?: string; masked?: string };

async function rpc(name: string, body: unknown): Promise<Record<string, unknown> | null> {
  const url = rpcUrl(name);
  if (!url) return null;
  try {
    const res = await fetch(url, { method: 'POST', headers: rpcHeaders(), body: JSON.stringify(body), cache: 'no-store' });
    return res.ok ? ((await res.json()) as Record<string, unknown>) : null;
  } catch {
    return null;
  }
}

export async function requestCode(token: string, target: string): Promise<Answer> {
  if (!SELF_TOKEN.test(token)) return { ok: false, error: 'inactive' };
  const out = await rpc('self_request_otp', { p_token: token, p_target: target });
  if (!out) return { ok: false, error: 'network' };
  return { ok: out.ok === true, error: out.error as string | undefined, masked: out.masked as string | undefined };
}

// The session secret never reaches page scripts: it is set here as an HttpOnly cookie for this link only.
export async function verifyCode(token: string, code: string): Promise<Answer> {
  if (!SELF_TOKEN.test(token)) return { ok: false, error: 'inactive' };
  const ua = (await headers()).get('user-agent');
  const out = await rpc('self_verify_otp', { p_token: token, p_code: code, p_user_agent: ua?.slice(0, 300) ?? null });
  if (!out) return { ok: false, error: 'network' };
  if (out.ok !== true || typeof out.session !== 'string') return { ok: false, error: out.error as string | undefined };
  const c = sessionCookie(token);
  (await cookies()).set(c.name, out.session, {
    httpOnly: true,
    sameSite: 'strict',
    secure: true,
    path: c.path,
    maxAge: 24 * 60 * 60,
  });
  return { ok: true };
}
