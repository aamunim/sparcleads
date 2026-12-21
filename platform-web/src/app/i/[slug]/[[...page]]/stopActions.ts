'use server';

import { headers } from 'next/headers';
import { rpcHeaders, rpcUrl } from '@/lib/publicForm';
import { STOP_TOKEN, type StopAnswer } from '@/lib/optout';

// The stop is recorded with the browser's name only; no IP address is sent or kept (D294).
export async function stopMessages(token: string, all: boolean): Promise<StopAnswer> {
  if (!STOP_TOKEN.test(token)) return { ok: false, error: 'unknown' };
  const url = rpcUrl('optout_page_submit');
  if (!url) return { ok: false, error: 'network' };
  const ua = (await headers()).get('user-agent');
  try {
    const res = await fetch(url, {
      method: 'POST',
      headers: rpcHeaders(),
      body: JSON.stringify({ p_token: token, p_all: all, p_user_agent: ua?.slice(0, 120) ?? null }),
      cache: 'no-store',
    });
    if (!res.ok) {
      const body = (await res.json().catch(() => null)) as { code?: string } | null;
      return { ok: false, error: body?.code === '54000' ? 'busy' : 'network' };
    }
    return (await res.json()) === true ? { ok: true } : { ok: false, error: 'unknown' };
  } catch {
    return { ok: false, error: 'network' };
  }
}
