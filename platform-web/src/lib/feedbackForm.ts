// The applicant feedback page (spec §2.59 E, decisions D241): /i/<slug>/f/<token>. Five stars, an
// optional comment and "may we contact you?". Single use; the link lasts 14 days.

import { rpcHeaders, rpcUrl } from "./publicForm";

export type Lang = "bn" | "en";

export type FeedbackInfo = {
  state: "open" | "done" | "expired" | "invalid";
  institution?: string;
  institution_bn?: string | null;
  short_name?: string | null;
  lang?: Lang;
  question_en?: string;
  question_bn?: string;
  ask_comment?: boolean;
};

// 128-bit tokens are 22 URL-safe characters; longer ones are allowed for later changes.
export const FEEDBACK_TOKEN = /^[A-Za-z0-9_-]{16,64}$/;
export const COMMENT_MAX = 500;

export const TEXT = {
  bn: {
    stars: ["খুব খারাপ", "খারাপ", "মোটামুটি", "ভালো", "খুব ভালো"],
    comment: "আরও কিছু বলতে চান? (ঐচ্ছিক)",
    contact: "এ বিষয়ে আমরা কি আপনার সাথে যোগাযোগ করতে পারি?",
    yes: "হ্যাঁ",
    no: "না",
    send: "পাঠান",
    sending: "পাঠানো হচ্ছে…",
    pick: "একটি তারকা বেছে নিন।",
    thanks: "ধন্যবাদ!",
    thanksBody: "আপনার মতামত আমরা পেয়েছি।",
    done: "আপনি আগেই উত্তর দিয়েছেন। ধন্যবাদ।",
    expired: "এই লিংকের মেয়াদ শেষ হয়ে গেছে।",
    invalid: "লিংকটি সঠিক নয়।",
    other: "English",
  },
  en: {
    stars: ["Very bad", "Bad", "Okay", "Good", "Very good"],
    comment: "Anything else to tell us? (optional)",
    contact: "May we contact you about this?",
    yes: "Yes",
    no: "No",
    send: "Send",
    sending: "Sending…",
    pick: "Please choose a star.",
    thanks: "Thank you!",
    thanksBody: "We have received your feedback.",
    done: "You already answered. Thank you.",
    expired: "This link has expired.",
    invalid: "This link is not valid.",
    other: "বাংলা",
  },
} as const;

const SEND_ERRORS: Record<Lang, Record<string, string>> = {
  bn: {
    busy: "এই মুহূর্তে অনেকে পাঠাচ্ছেন। কয়েক মিনিট পর আবার চেষ্টা করুন।",
    network: "ইন্টারনেট সংযোগে সমস্যা। আবার চেষ্টা করুন।",
    invalid: "তথ্যগুলো আবার দেখে পাঠান।",
  },
  en: {
    busy: "Many people are sending right now. Try again in a few minutes.",
    network: "Connection problem. Please try again.",
    invalid: "Please check and send again.",
  },
};

export function sendError(lang: Lang, code: string | null | undefined): string {
  return SEND_ERRORS[lang][code ?? ""] ?? SEND_ERRORS[lang].invalid;
}

export function institutionName(info: FeedbackInfo, lang: Lang): string {
  if (lang === "bn") return info.institution_bn || info.institution || "";
  return info.institution || info.institution_bn || "";
}

export function question(info: FeedbackInfo, lang: Lang): string {
  return (lang === "bn" ? info.question_bn : info.question_en) || info.question_bn || info.question_en || "";
}

/** What the page sends: a rating 1–5, the trimmed comment (if asked and given) and contact yes/no. */
export function feedbackPayload(
  token: string,
  rating: number,
  comment: string,
  contactOk: boolean,
  info: FeedbackInfo,
): { p_token: string; p_rating: number; p_comment: string | null; p_contact_ok: boolean } | null {
  if (!Number.isInteger(rating) || rating < 1 || rating > 5) return null;
  const c = info.ask_comment === false ? "" : comment.trim().slice(0, COMMENT_MAX);
  return { p_token: token, p_rating: rating, p_comment: c || null, p_contact_ok: contactOk };
}

export async function fetchFeedbackInfo(
  token: string,
  fetcher: typeof fetch = fetch,
): Promise<FeedbackInfo | null> {
  const url = rpcUrl("public_feedback_info");
  if (!url || !process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY) return null;
  if (!FEEDBACK_TOKEN.test(token)) return { state: "invalid" };
  try {
    const res = await fetcher(url, {
      method: "POST",
      headers: rpcHeaders(),
      body: JSON.stringify({ p_token: token }),
      cache: "no-store",
    });
    if (!res.ok) return null;
    return (await res.json()) as FeedbackInfo;
  } catch {
    return null;
  }
}
