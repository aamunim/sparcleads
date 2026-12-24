// The public refer and apply pages (spec §6.3 [03 §14], decisions D201):
// /i/<slug>/refer/<code> and /i/<slug>/apply[?ref=<code>]. One request to load, one to send.

import { nameIn, say, type PageLang } from "./pageLang";

export type FormCourse = {
  id: string;
  name: string;
  name_bn?: string | null;
  /** The class's branch; absent for a class of every branch (D290). */
  branch_id?: string | null;
};

export type FormBranch = { id: string; name: string };

export type FormInfo = {
  open: boolean;
  institution?: string;
  institution_bn?: string | null;
  short_name?: string | null;
  phone?: string | null;
  address?: string | null;
  inviter?: { code: string; name?: string | null; info?: string | null } | null;
  courses?: FormCourse[];
  /** The active branches, only when there are two or more (D290). */
  branches?: FormBranch[];
  form_token?: string;
  /** The published layout (D230): which built-in fields show or are required, and the form's texts. */
  layout?: FormLayout | null;
  /** The institution's own fields this form shows, in order (D230). */
  custom_fields?: PublicField[];
};

export type FormLayout = {
  sections?: {
    fields?: { key: string; hidden?: boolean; required?: boolean }[];
  }[];
  texts?: {
    thanks_bn?: string;
    thanks_en?: string;
    intro_bn?: string;
    intro_en?: string;
  };
};

export type PublicFieldOption = {
  key: string;
  label_bn?: string;
  label_en?: string;
};

type FieldTest = { key: string; values: string[] };

export type PublicField = {
  key: string;
  type: string;
  label_bn: string;
  label_en?: string;
  help_bn?: string | null;
  options?: PublicFieldOption[];
  required?: boolean;
  /** Shown only when another own field holds one of these values (D255); `more` adds others, all or any of them (D388). */
  show_if?: (FieldTest & { match?: string; more?: FieldTest[] }) | null;
  /** The titled section the field starts or belongs to (D255); absent for the first section. */
  section?: number | null;
  section_bn?: string | null;
  section_en?: string | null;
};

export type FieldRule = "show" | "required" | "hidden";

/** How the layout treats a built-in field; the course is required by default, the rest shown. */
export function fieldRule(info: FormInfo, key: string): FieldRule {
  for (const s of info.layout?.sections ?? []) {
    for (const f of s.fields ?? []) {
      if (f.key === key)
        return f.hidden ? "hidden" : f.required ? "required" : "show";
    }
  }
  return key === "course" ? "required" : "show";
}

/** Custom field values as typed on the page: text, a choice key, several choice keys, or yes / no. */
export type CustomRaw = Record<string, string | string[] | boolean | undefined>;

const NUMBER_TYPES = new Set(["integer", "decimal", "currency", "rating"]);

/** Whether a field's condition holds for the answers so far (a field without one always shows). */
export function fieldShows(f: PublicField, raw: CustomRaw): boolean {
  const c = f.show_if;
  if (!c) return true;
  const parts = [c, ...(c.more ?? [])];
  return c.match === "any" ? parts.some((p) => testHolds(p, raw)) : parts.every((p) => testHolds(p, raw));
}

function testHolds(c: FieldTest, raw: CustomRaw): boolean {
  const v = raw[c.key];
  const picked =
    v === undefined
      ? []
      : Array.isArray(v)
        ? v
        : typeof v === "boolean"
          ? [String(v)]
          : [v];
  return picked.some((p) => c.values.includes(p));
}

/** The fields to show now, grouped by section in order: [title or null, fields]. */
export function fieldGroups(
  fields: PublicField[],
  raw: CustomRaw,
  english = false,
): [string | null, PublicField[]][] {
  const out: [string | null, PublicField[]][] = [];
  let last: number | null | undefined = undefined;
  for (const f of fields) {
    if (!fieldShows(f, raw)) continue;
    const sec = f.section ?? null;
    if (out.length === 0 || sec !== last) {
      out.push([
        sec === null ? null : ((english && f.section_en) || (f.section_bn ?? f.section_en ?? "")),
        [],
      ]);
      last = sec;
    }
    out[out.length - 1][1].push(f);
  }
  return out;
}

/** The values to send, typed the way the server checks them; empty ones left out. Null when a number is not a number. */
export function customValues(
  fields: PublicField[],
  raw: CustomRaw,
): Record<string, unknown> | null {
  const out: Record<string, unknown> = {};
  for (const f of fields) {
    if (!fieldShows(f, raw)) continue;
    const v = raw[f.key];
    if (v === undefined || v === "" || (Array.isArray(v) && v.length === 0))
      continue;
    if (NUMBER_TYPES.has(f.type)) {
      const n = Number(
        String(v)
          .replace(/[০-৯]/g, (c) => String("০১২৩৪৫৬৭৮৯".indexOf(c)))
          .trim(),
      );
      if (!Number.isFinite(n) || (f.type === "integer" && !Number.isInteger(n)))
        return null;
      out[f.key] = n;
    } else if (f.type === "phone") {
      out[f.key] = bdMobile(String(v)) ?? String(v);
    } else {
      out[f.key] = typeof v === "string" ? v.trim() : v;
    }
  }
  return out;
}

/** The first required custom field left empty, or null. */
export function missingCustom(
  fields: PublicField[],
  raw: CustomRaw,
): string | null {
  for (const f of fields) {
    if (!fieldShows(f, raw)) continue;
    const v = raw[f.key];
    if (
      f.required &&
      (v === undefined || v === "" || (Array.isArray(v) && v.length === 0))
    )
      return f.key;
  }
  return null;
}

export type FormKey = "public_apply" | "public_refer";

// Main codes are 8 letters, extra link codes XXXX-XXXX; typed codes may lose the dash or case.
export const REF_CODE = /^[A-Za-z0-9]{4}-?[A-Za-z0-9]{4}$/;

export const EDUCATION = [
  "SSC",
  "HSC",
  "স্নাতক (অনার্স/ডিগ্রি)",
  "স্নাতকোত্তর",
  "অন্যান্য",
] as const;
export const CALL_TIMES = [
  "সকাল",
  "দুপুর",
  "বিকাল",
  "সন্ধ্যা",
  "যেকোনো সময়",
] as const;
export const ANY_TIME = CALL_TIMES[4];

const CHOICES_EN: Record<string, string> = {
  "স্নাতক (অনার্স/ডিগ্রি)": "Bachelor (honours / degree)",
  স্নাতকোত্তর: "Master's",
  অন্যান্য: "Other",
  সকাল: "Morning",
  দুপুর: "Noon",
  বিকাল: "Afternoon",
  সন্ধ্যা: "Evening",
  "যেকোনো সময়": "Any time",
};
/** What a choice is called on the page. The office always gets the Bangla value, whatever the page's language. */
export const choiceName = (v: string, lang: PageLang): string =>
  (lang === "en" && CHOICES_EN[v]) || v;

/** 01XXXXXXXXX from what people type (spaces, dashes, +880 / 880). Null when it is not a BD mobile. */
export function bdMobile(raw: string): string | null {
  let d = raw.replace(/[\s()-]/g, "");
  d = d.replace(/^[০-৯]+$/, (m) =>
    m.replace(/[০-৯]/g, (c) => String("০১২৩৪৫৬৭৮৯".indexOf(c))),
  );
  if (d.startsWith("+880")) d = "0" + d.slice(4);
  else if (d.startsWith("880")) d = "0" + d.slice(3);
  return /^01[3-9]\d{8}$/.test(d) ? d : null;
}

export function collegeName(info: FormInfo, lang: PageLang = "bn"): string {
  return (
    info.short_name ||
    nameIn(lang, { name: info.institution, name_bn: info.institution_bn })
  );
}

/** The tab title names the inviter when there is one. */
export function tabTitle(info: FormInfo): string {
  const college = collegeName(info);
  const who = info.inviter?.name;
  return who
    ? `${who} আপনাকে আমন্ত্রণ জানিয়েছেন · ${college}`
    : `ভর্তির আবেদন · ${college}`;
}

export type FormFields = {
  name: string;
  phone: string;
  course_id: string;
  /** The branch picked on the page (D290); a class of one branch decides it anyway. */
  branch_id?: string;
  education: string;
  call_time: string;
  area: string;
  note: string;
};

/** With two or more branches the page asks for one and shows its classes and those for every branch (D290). */
export function coursesIn(
  info: FormInfo,
  branchId: string | undefined,
): FormCourse[] {
  const all = info.courses ?? [];
  if (!branchId || (info.branches?.length ?? 0) < 2) return all;
  return all.filter((c) => !c.branch_id || c.branch_id === branchId);
}

export type FieldError = "name" | "phone" | "branch" | "course" | "required";

/**
 * Course is required when the page offers any course (a single-course link preselects it) and the layout
 * does not make it optional or hide it; other fields the layout requires must be filled (D230).
 */
export function validate(f: FormFields, info: FormInfo): FieldError | null {
  if (f.name.trim().length === 0 || f.name.trim().length > 80) return "name";
  if (!bdMobile(f.phone)) return "phone";
  // a required branch counts only when the page asks for one: two or more branches (D293)
  if (
    (info.branches?.length ?? 0) > 1 &&
    fieldRule(info, "branch") === "required" &&
    !f.branch_id
  )
    return "branch";
  const courseRule = fieldRule(info, "course");
  if ((info.courses?.length ?? 0) > 0 && courseRule !== "hidden") {
    const picked = coursesIn(info, f.branch_id).some(
      (c) => c.id === f.course_id,
    );
    if (!picked && (courseRule === "required" || f.course_id !== ""))
      return "course";
  }
  for (const k of ["education", "call_time", "area", "note"] as const) {
    if (fieldRule(info, k) === "required" && f[k].trim() === "")
      return "required";
  }
  return null;
}

const ERRORS: Record<string, [bn: string, en: string]> = {
  name: [
    "অনুগ্রহ করে আপনার পুরো নাম লিখুন।",
    "Please type your full name.",
  ],
  phone: [
    "সঠিক মোবাইল নম্বর দিন (01XXXXXXXXX)।",
    "Give a right mobile number (01XXXXXXXXX).",
  ],
  branch: [
    "একটি শাখা বেছে নিন।",
    "Choose a branch.",
  ],
  course: [
    "একটি কোর্স বেছে নিন।",
    "Choose a course.",
  ],
  required: [
    "তারকা (*) দেওয়া সব ঘর পূরণ করুন।",
    "Fill in every box with a star (*).",
  ],
  number: [
    "সংখ্যার ঘরে শুধু সংখ্যা লিখুন।",
    "Write only numbers in number boxes.",
  ],
  busy: [
    "এই মুহূর্তে অনেকে ফর্ম পাঠাচ্ছেন। কয়েক মিনিট পর আবার চেষ্টা করুন।",
    "Many people are sending the form right now. Try again in a few minutes.",
  ],
  too_many: [
    "এই নম্বর থেকে অনেকবার পাঠানো হয়েছে। এক ঘণ্টা পর আবার চেষ্টা করুন।",
    "This number was sent too many times. Try again in an hour.",
  ],
  expired: [
    "পাতাটি অনেকক্ষণ খোলা ছিল। পাতাটি রিফ্রেশ করে আবার পাঠান।",
    "The page was open for a long time. Refresh it and send again.",
  ],
  closed: [
    "এই ফর্মটি এখন বন্ধ আছে।",
    "This form is closed now.",
  ],
  invalid: [
    "তথ্যগুলো আবার দেখে পাঠান।",
    "Look at the answers again, then send.",
  ],
  wrong_code: [
    "কোডটি মেলেনি। আবার চেষ্টা করুন।",
    "The code does not match. Try again.",
  ],
  wait: [
    "একটু পরে নতুন কোড চাইতে পারবেন।",
    "You can ask for a new code a little later.",
  ],
  code_limit: [
    "এখন আর নতুন কোড পাঠানো যাচ্ছে না। কিছুক্ষণ পর ফর্মটি আবার পাঠান।",
    "No more new codes now. Send the form again later.",
  ],
  network: [
    "ইন্টারনেট সংযোগে সমস্যা। আবার চেষ্টা করুন।",
    "No connection. Try again.",
  ],
};

export function errorText(
  code: string | null | undefined,
  lang: PageLang = "bn",
): string {
  return say(lang)(...(ERRORS[code ?? ""] ?? ERRORS.invalid));
}

export function rpcUrl(name: string): string | null {
  const url = process.env.NEXT_PUBLIC_SUPABASE_URL;
  return url ? `${url}/rest/v1/rpc/${name}` : null;
}

export function rpcHeaders(): Record<string, string> {
  const key = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY ?? "";
  return {
    apikey: key,
    authorization: `Bearer ${key}`,
    "content-type": "application/json",
  };
}

/** Each load gets a fresh signed form token, so this is never cached. */
export async function fetchFormInfo(
  slug: string,
  formKey: FormKey,
  ref: string | null,
  fetcher: typeof fetch = fetch,
): Promise<FormInfo | null> {
  const url = rpcUrl("public_form_info");
  if (!url || !process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY) return null;
  if (ref !== null && !REF_CODE.test(ref)) return { open: false };
  try {
    const res = await fetcher(url, {
      method: "POST",
      headers: rpcHeaders(),
      body: JSON.stringify({ p_slug: slug, p_form_key: formKey, p_ref: ref }),
      cache: "no-store",
    });
    if (!res.ok) return null;
    return (await res.json()) as FormInfo;
  } catch {
    return null;
  }
}
