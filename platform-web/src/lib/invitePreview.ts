// The /join/<token> page (spec §1.29.4): what to show before the app is installed or opened.

export type InvitePreview = {
  state: 'valid' | 'expired' | 'revoked' | 'used' | 'institution_unavailable' | 'not_found';
  institution_name?: string;
  institution_name_bn?: string | null;
  role_name_en?: string;
  role_name_bn?: string;
  inviter_name?: string;
  target_hint?: string | null;
  expires_at?: string;
};

export type JoinView = {
  ok: boolean;
  titleEn: string;
  titleBn: string;
  bodyEn: string;
  bodyBn: string;
};

export const PLAY_URL = 'https://play.google.com/store/apps/details?id=com.sparcleads.admissiontracker';
export const TOKEN = /^[A-Za-z0-9_-]{32,64}$/;

export function joinView(p: InvitePreview | null): JoinView {
  if (!p || p.state === 'not_found') {
    return {
      ok: false,
      titleEn: 'This invite is not valid',
      titleBn: 'এই আমন্ত্রণটি সঠিক নয়',
      bodyEn: 'Check the link, or ask for a new invite.',
      bodyBn: 'লিংকটি দেখে নিন, অথবা নতুন আমন্ত্রণ চান।',
    };
  }
  const inviter = p.inviter_name ?? 'Someone';
  const ask = { en: `Ask ${inviter} for a new invite.`, bn: `${inviter}-এর কাছে নতুন আমন্ত্রণ চান।` };
  switch (p.state) {
    case 'valid':
      return {
        ok: true,
        titleEn: p.institution_name ?? 'Admission Tracker',
        titleBn: p.institution_name_bn ?? p.institution_name ?? 'অ্যাডমিশন ট্র্যাকার',
        bodyEn: `${inviter} invited you as ${p.role_name_en ?? 'a member'}.`,
        bodyBn: `${inviter} আপনাকে ${p.role_name_bn ?? 'সদস্য'} হিসেবে আমন্ত্রণ জানিয়েছেন।`,
      };
    case 'expired':
      return { ok: false, titleEn: 'This invite has expired', titleBn: 'এই আমন্ত্রণের মেয়াদ শেষ', bodyEn: ask.en, bodyBn: ask.bn };
    case 'revoked':
      return { ok: false, titleEn: 'This invite is no longer valid', titleBn: 'এই আমন্ত্রণ আর চালু নেই', bodyEn: ask.en, bodyBn: ask.bn };
    case 'used':
      return { ok: false, titleEn: 'This invite was already used', titleBn: 'এই আমন্ত্রণ আগেই ব্যবহার হয়েছে', bodyEn: ask.en, bodyBn: ask.bn };
    case 'institution_unavailable':
      return {
        ok: false,
        titleEn: "This institution can't take new members right now",
        titleBn: 'এই প্রতিষ্ঠান এখন নতুন সদস্য নিতে পারছে না',
        bodyEn: 'Please try again later.',
        bodyBn: 'পরে আবার চেষ্টা করুন।',
      };
  }
}

// Calls the public RPC with the anon key. Returns null when Supabase is not configured or unreachable.
export async function fetchPreview(token: string, fetcher: typeof fetch = fetch): Promise<InvitePreview | null> {
  const url = process.env.NEXT_PUBLIC_SUPABASE_URL;
  const key = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY;
  if (!url || !key || !TOKEN.test(token)) return null;
  try {
    const res = await fetcher(`${url}/rest/v1/rpc/invitation_preview`, {
      method: 'POST',
      headers: { apikey: key, authorization: `Bearer ${key}`, 'content-type': 'application/json' },
      body: JSON.stringify({ p_token: token }),
      cache: 'no-store',
    });
    if (!res.ok) return null;
    return (await res.json()) as InvitePreview;
  } catch {
    return null;
  }
}
