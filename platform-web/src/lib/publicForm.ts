// The public refer and apply pages (spec §6.3 [03 §14], decisions D201):
// /i/<slug>/refer/<code> and /i/<slug>/apply[?ref=<code>]. One request to load, one to send.

export type FormCourse = { id: string; name: string; name_bn?: string | null };

export type FormInfo = {
  open: boolean;
  institution?: string;
  institution_bn?: string | null;
  short_name?: string | null;
  phone?: string | null;
  address?: string | null;
  inviter?: { code: string; name?: string | null; info?: string | null } | null;
  courses?: FormCourse[];
  form_token?: string;
};

export type FormKey = 'public_apply' | 'public_refer';

// Main codes are 8 letters, extra link codes XXXX-XXXX; typed codes may lose the dash or case.
export const REF_CODE = /^[A-Za-z0-9]{4}-?[A-Za-z0-9]{4}$/;

export const EDUCATION = ['SSC', 'HSC', 'স্নাতক (অনার্স/ডিগ্রি)', 'স্নাতকোত্তর', 'অন্যান্য'] as const;
export const CALL_TIMES = ['সকাল', 'দুপুর', 'বিকাল', 'সন্ধ্যা', 'যেকোনো সময়'] as const;

/** 01XXXXXXXXX from what people type (spaces, dashes, +880 / 880). Null when it is not a BD mobile. */
export function bdMobile(raw: string): string | null {
  let d = raw.replace(/[\s()-]/g, '');
  d = d.replace(/^[০-৯]+$/, (m) => m.replace(/[০-৯]/g, (c) => String('০১২৩৪৫৬৭৮৯'.indexOf(c))));
  if (d.startsWith('+880')) d = '0' + d.slice(4);
  else if (d.startsWith('880')) d = '0' + d.slice(3);
  return /^01[3-9]\d{8}$/.test(d) ? d : null;
}

export function collegeName(info: FormInfo): string {
  return info.short_name || info.institution_bn || info.institution || '';
}

/** The tab title names the inviter when there is one. */
export function tabTitle(info: FormInfo): string {
  const college = collegeName(info);
  const who = info.inviter?.name;
  return who ? `${who} আপনাকে আমন্ত্রণ জানিয়েছেন · ${college}` : `ভর্তির আবেদন · ${college}`;
}

export type FormFields = {
  name: string;
  phone: string;
  course_id: string;
  education: string;
  call_time: string;
  area: string;
  note: string;
};

export type FieldError = 'name' | 'phone' | 'course';

/** Course is required when the page offers any course (a single-course link preselects it). */
export function validate(f: FormFields, info: FormInfo): FieldError | null {
  if (f.name.trim().length === 0 || f.name.trim().length > 80) return 'name';
  if (!bdMobile(f.phone)) return 'phone';
  if ((info.courses?.length ?? 0) > 0 && !info.courses!.some((c) => c.id === f.course_id)) return 'course';
  return null;
}

const ERRORS: Record<string, string> = {
  name: 'অনুগ্রহ করে আপনার পুরো নাম লিখুন।',
  phone: 'সঠিক মোবাইল নম্বর দিন (01XXXXXXXXX)।',
  course: 'একটি কোর্স বেছে নিন।',
  busy: 'এই মুহূর্তে অনেকে ফর্ম পাঠাচ্ছেন। কয়েক মিনিট পর আবার চেষ্টা করুন।',
  too_many: 'এই নম্বর থেকে অনেকবার পাঠানো হয়েছে। এক ঘণ্টা পর আবার চেষ্টা করুন।',
  expired: 'পাতাটি অনেকক্ষণ খোলা ছিল। পাতাটি রিফ্রেশ করে আবার পাঠান।',
  closed: 'এই ফর্মটি এখন বন্ধ আছে।',
  invalid: 'তথ্যগুলো আবার দেখে পাঠান।',
  wrong_code: 'কোডটি মেলেনি। আবার চেষ্টা করুন।',
  network: 'ইন্টারনেট সংযোগে সমস্যা। আবার চেষ্টা করুন।',
};

export function errorText(code: string | null | undefined): string {
  return ERRORS[code ?? ''] ?? ERRORS.invalid;
}

export function rpcUrl(name: string): string | null {
  const url = process.env.NEXT_PUBLIC_SUPABASE_URL;
  return url ? `${url}/rest/v1/rpc/${name}` : null;
}

export function rpcHeaders(): Record<string, string> {
  const key = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY ?? '';
  return { apikey: key, authorization: `Bearer ${key}`, 'content-type': 'application/json' };
}

/** Each load gets a fresh signed form token, so this is never cached. */
export async function fetchFormInfo(
  slug: string,
  formKey: FormKey,
  ref: string | null,
  fetcher: typeof fetch = fetch,
): Promise<FormInfo | null> {
  const url = rpcUrl('public_form_info');
  if (!url || !process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY) return null;
  if (ref !== null && !REF_CODE.test(ref)) return { open: false };
  try {
    const res = await fetcher(url, {
      method: 'POST',
      headers: rpcHeaders(),
      body: JSON.stringify({ p_slug: slug, p_form_key: formKey, p_ref: ref }),
      cache: 'no-store',
    });
    if (!res.ok) return null;
    return (await res.json()) as FormInfo;
  } catch {
    return null;
  }
}
