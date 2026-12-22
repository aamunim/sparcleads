// The public account-deletion page /delete-account (spec §1.10, decisions D300; Google Play). Two
// routes: sign in and delete at once, or leave a request that platform staff decide in the console.

import { rpcHeaders, rpcUrl } from './publicForm';

export type RequestInput = { name: string; contact: string; note: string };
export type SignInInput = { email: string; password: string; reason: string; confirm: string };

export type DeleteOutcome =
  | { ok: true }
  | { ok: false; error: 'input' | 'confirm' | 'wrong' | 'two_step' | 'busy' | 'network' }
  | { ok: false; error: 'refused'; message: string };

export type RequestOutcome = { ok: true } | { ok: false; error: 'input' | 'busy' | 'network' };

export const DELETE_ERRORS: Record<string, { bn: string; en: string }> = {
  input: { bn: 'ইমেইল আর পাসওয়ার্ড দিন।', en: 'Write your email and password.' },
  confirm: { bn: 'নিশ্চিত করতে DELETE লিখুন।', en: 'Type DELETE to confirm.' },
  wrong: { bn: 'ইমেইল বা পাসওয়ার্ড ঠিক নয়।', en: 'The email or password is not right.' },
  two_step: {
    bn: 'এই অ্যাকাউন্টে দুই ধাপে সাইন-ইন চালু আছে। অ্যাপ থেকে মুছুন, অথবা নিচের অনুরোধ পাঠান।',
    en: 'This account uses two-step sign-in. Delete it in the app, or send the request.',
  },
  busy: { bn: 'অনেকবার চেষ্টা হয়েছে। পরে আবার চেষ্টা করুন।', en: 'Too many tries. Try again later.' },
  network: { bn: 'সংযোগ পাওয়া যায়নি। আবার চেষ্টা করুন।', en: 'Could not connect. Try again.' },
};

/** DELETE, in any letter case. */
export const confirmed = (s: string): boolean => s.trim().toUpperCase() === 'DELETE';

export function checkRequest(i: RequestInput): boolean {
  return i.name.trim().length > 0 && i.contact.trim().length >= 5;
}

export async function sendRequest(i: RequestInput, fetcher: typeof fetch = fetch): Promise<RequestOutcome> {
  if (!checkRequest(i)) return { ok: false, error: 'input' };
  const url = rpcUrl('request_account_deletion');
  if (!url) return { ok: false, error: 'network' };
  try {
    const res = await fetcher(url, {
      method: 'POST',
      headers: rpcHeaders(),
      body: JSON.stringify({
        p_name: i.name.slice(0, 120),
        p_contact: i.contact.slice(0, 120),
        p_note: i.note.slice(0, 500) || null,
      }),
      cache: 'no-store',
    });
    if (res.ok) return { ok: true };
    const body = (await res.json().catch(() => null)) as { code?: string } | null;
    return { ok: false, error: body?.code === '54000' ? 'busy' : body?.code === '22023' ? 'input' : 'network' };
  } catch {
    return { ok: false, error: 'network' };
  }
}

/**
 * Signs in, deletes and keeps nothing: no cookie is set and the token is used only here. An account with
 * two-step sign-in is refused, so a password alone never deletes it.
 */
export async function deleteWithPassword(i: SignInInput, fetcher: typeof fetch = fetch): Promise<DeleteOutcome> {
  if (!i.email.trim() || !i.password) return { ok: false, error: 'input' };
  if (!confirmed(i.confirm)) return { ok: false, error: 'confirm' };
  const base = process.env.NEXT_PUBLIC_SUPABASE_URL;
  const rpc = rpcUrl('delete_my_account');
  if (!base || !rpc) return { ok: false, error: 'network' };
  try {
    const signIn = await fetcher(`${base}/auth/v1/token?grant_type=password`, {
      method: 'POST',
      headers: rpcHeaders(),
      body: JSON.stringify({ email: i.email.trim(), password: i.password }),
      cache: 'no-store',
    });
    if (!signIn.ok) return { ok: false, error: signIn.status === 429 ? 'busy' : signIn.status < 500 ? 'wrong' : 'network' };
    const session = (await signIn.json()) as { access_token?: string; user?: { id?: string; factors?: { status?: string }[] | null } };
    if (!session.access_token) return { ok: false, error: 'network' };
    const headers = { ...rpcHeaders(), authorization: `Bearer ${session.access_token}` };
    const signOut = () => fetcher(`${base}/auth/v1/logout?scope=local`, { method: 'POST', headers, cache: 'no-store' }).catch(() => null);
    if (session.user?.factors?.some((f) => f.status === 'verified')) {
      await signOut();
      return { ok: false, error: 'two_step' };
    }
    const res = await fetcher(rpc, {
      method: 'POST',
      headers,
      body: JSON.stringify({ p_password: i.password, p_reason: i.reason.slice(0, 500) || null }),
      cache: 'no-store',
    });
    const body = (await res.json().catch(() => null)) as { deleted?: boolean; code?: string; message?: string } | null;
    if (res.ok && body?.deleted) {
      // the photo goes too, while this token still works (D301); the account is gone either way
      if (session.user?.id) {
        await fetcher(`${base}/storage/v1/object/avatars/${session.user.id}/photo.jpg`, { method: 'DELETE', headers, cache: 'no-store' })
          .catch(() => null);
      }
      return { ok: true };
    }
    await signOut();
    // the server's own words, e.g. "You are the only Owner of …"
    if (body?.code === '55000' && body.message) return { ok: false, error: 'refused', message: body.message };
    return { ok: false, error: res.ok ? 'wrong' : 'network' };
  } catch {
    return { ok: false, error: 'network' };
  }
}
