'use server';

import { cookies, headers } from 'next/headers';
import { rpcHeaders, rpcUrl } from '@/lib/publicForm';
import { SELF_TOKEN, sessionCookie, type SelfForm } from '@/lib/selfService';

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

async function session(token: string): Promise<string | null> {
  return (await cookies()).get(sessionCookie(token).name)?.value ?? null;
}

export async function loadForm(token: string): Promise<SelfForm> {
  if (!SELF_TOKEN.test(token)) return { ok: false, error: 'closed' };
  const out = await rpc('self_form', { p_token: token, p_session: await session(token) });
  return (out as SelfForm | null) ?? { ok: false, error: 'network' };
}

export async function saveForm(token: string, values: Record<string, unknown>, submit: boolean): Promise<Answer> {
  if (!SELF_TOKEN.test(token)) return { ok: false, error: 'closed' };
  const out = await rpc('self_form_save', {
    p_token: token,
    p_session: await session(token),
    p_values: values,
    p_submit: submit,
  });
  if (!out) return { ok: false, error: 'network' };
  return { ok: out.ok === true, error: out.error as string | undefined };
}

export async function removeFile(token: string, file: string): Promise<Answer> {
  if (!SELF_TOKEN.test(token)) return { ok: false, error: 'closed' };
  const out = await rpc('self_file_remove', { p_token: token, p_session: await session(token), p_file: file });
  if (!out) return { ok: false, error: 'network' };
  return { ok: out.ok === true, error: out.error as string | undefined };
}

async function step(name: string, token: string, body: Record<string, unknown>): Promise<Answer> {
  if (!SELF_TOKEN.test(token)) return { ok: false, error: 'closed' };
  const out = await rpc(name, { p_token: token, p_session: await session(token), ...body });
  if (!out) return { ok: false, error: 'network' };
  return { ok: out.ok === true, error: out.error as string | undefined };
}

export async function bookSlot(token: string, slot: string): Promise<Answer> {
  return step('self_book_slot', token, { p_slot: slot });
}

export async function cancelSlot(token: string, test: string): Promise<Answer> {
  return step('self_cancel_slot', token, { p_test: test });
}

export async function answerOffer(token: string, accept: boolean, text: string): Promise<Answer> {
  return step('self_offer_answer', token, { p_accept: accept, p_text: text });
}

/** The address of the pay page for what is due; the link is made when the applicant asks to pay. */
export async function startPayment(token: string): Promise<Answer & { url?: string }> {
  if (!SELF_TOKEN.test(token)) return { ok: false, error: 'closed' };
  const out = await rpc('self_pay_start', { p_token: token, p_session: await session(token) });
  if (!out) return { ok: false, error: 'network' };
  if (out.ok !== true || typeof out.pay !== 'string' || !SELF_TOKEN.test(out.pay)) {
    return { ok: false, error: (out.error as string | undefined) ?? 'closed' };
  }
  return { ok: true, url: `/pay/${out.pay}` };
}
