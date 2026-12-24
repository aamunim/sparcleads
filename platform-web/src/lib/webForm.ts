import { bdMobile } from './publicForm';

// Adding and editing a lead on the website (D343). The same rules as the app's form: the institution's layout (D230, D255),
// its own fields (D229), and the same row for create_lead / update_lead. Used in the browser and again on the server.

type Json = Record<string, unknown>;
type Option = { key: string; label_en?: string; label_bn?: string };
export type FieldDef = {
  id: string; key: string; type: string; label_en: string; label_bn: string; help_en: string | null; help_bn: string | null;
  config: { required?: boolean; options?: Option[] } & Json; sort: number; archived: boolean;
};
type Mode = 'hidden' | 'required' | 'show';
/** One field and the values it may have; `more` (D388) adds others, all of which must hold, or any of them. */
type Condition = { key: string; values: string[]; any?: boolean; more?: { key: string; values: string[] }[] };
type Section = { title_en: string; title_bn: string };
export type Rules = {
  modes: Record<string, Mode>; order: string[]; when: Record<string, Condition>; sections: Record<string, Section>; clearHidden: boolean;
};

/** Everything typed, as text; several choices joined with a comma. */
export type Values = {
  name: string; phone: string; phone_intro: string; whatsapp_same: boolean; whatsapp_number: string; whatsapp_username: string; courses: string[];
  branch_id: string; source_id: string; rating: string; referred_by: string; alt_phone: string; alt_phone_intro: string; email: string; area: string;
  workplace: string; guardian_name: string; guardian_phone: string; guardian_phone_intro: string; guardian_relation: string; notes: string;
  custom: Record<string, string>;
  /** How a payment was made: only the payment form fills it, for the conditions of its own fields (D384). */
  method: string;
};

export const EMPTY: Values = {
  name: '', phone: '', phone_intro: '', whatsapp_same: true, whatsapp_number: '', whatsapp_username: '', courses: [], branch_id: '', source_id: '', rating: '',
  referred_by: '', alt_phone: '', alt_phone_intro: '', email: '', area: '', workplace: '', guardian_name: '', guardian_phone: '', guardian_phone_intro: '',
  guardian_relation: '', notes: '', custom: {}, method: '',
};

const TYPES = ['text', 'long_text', 'integer', 'decimal', 'currency', 'date', 'yes_no', 'dropdown', 'multi_select', 'rating', 'phone', 'email', 'url'];
const EMAIL = /^[^@\s]+@[^@\s]+\.[^@\s]+$/;
const list = (v: unknown): Json[] => (Array.isArray(v) ? v.filter((x) => x && typeof x === 'object') : []);
const digits = (s: string) => s.replace(/[০-৯]/g, (d) => String('০১২৩৪৫৬৭৮৯'.indexOf(d)));

function conditionFrom(x: unknown): Condition | null {
  const part = (c: Json | undefined) => (c && typeof c.key === 'string' && Array.isArray(c.values) && c.values.length ? { key: c.key, values: c.values.map(String) } : null);
  const first = part(x as Json | undefined);
  const more = list((x as Json | undefined)?.more).map(part).filter((p) => p !== null);
  return first && more.length ? { ...first, any: (x as Json).match === 'any', more } : first;
}

export function rulesFrom(layout: unknown): Rules {
  const r: Rules = { modes: {}, order: [], when: {}, sections: {}, clearHidden: false };
  const l = (layout && typeof layout === 'object' ? layout : {}) as Json;
  r.clearHidden = l.clear_hidden_on_save === true;
  list(l.sections).forEach((s, i) => list(s.fields).forEach((f, j) => {
    const key = typeof f.key === 'string' ? f.key : null;
    if (!key) return;
    r.modes[key] = f.hidden === true ? 'hidden' : f.required === true ? 'required' : 'show';
    r.order.push(key);
    const c = conditionFrom(f.show_if);
    if (c) r.when[key] = c;
    if (i > 0 && j === 0) r.sections[key] = { title_en: String(s.title_en ?? ''), title_bn: String(s.title_bn ?? '') };
  }));
  return r;
}

const mode = (r: Rules, key: string): Mode => r.modes[key] ?? (key === 'course' ? 'required' : 'show');
export const isHidden = (r: Rules, key: string) => mode(r, key) === 'hidden';
export const isRequired = (r: Rules, key: string) => mode(r, key) === 'required';

function holds(r: Rules, key: string, v: Values): boolean {
  const c = r.when[key];
  if (!c) return true;
  const parts = [c, ...(c.more ?? [])];
  return c.any ? parts.some((p) => partHolds(p, v)) : parts.every((p) => partHolds(p, v));
}

function partHolds(c: { key: string; values: string[] }, v: Values): boolean {
  if (c.key === 'course') return v.courses.some((id) => c.values.includes(id));
  if (c.key === 'method' && v.method) return c.values.includes(v.method); // a name, which may hold a comma
  const picked: Record<string, string> = { rating: v.rating, source: v.source_id, branch: v.branch_id };
  return (picked[c.key] ?? v.custom[c.key] ?? '').split(',').some((x) => c.values.includes(x.trim()) && x.trim() !== '');
}

const canFill = (f: FieldDef) => !f.archived && TYPES.includes(f.type);

/** The own fields the form shows for these values, in the layout's order. */
export function ownFields(defs: FieldDef[], r: Rules, v: Values): (FieldDef & { required: boolean })[] {
  const pos = (k: string) => { const i = r.order.indexOf(k); return i < 0 ? Infinity : i; };
  return defs.filter((f) => canFill(f) && !isHidden(r, f.key) && holds(r, f.key, v))
    .sort((a, b) => (pos(a.key) === pos(b.key) ? a.sort - b.sort : pos(a.key) - pos(b.key)))
    .map((f) => ({ ...f, required: isRequired(r, f.key) || f.config.required === true }));
}

/** The shown fields in the layout's titled sections; the untitled ones come first. */
export function sectionsOf<F extends { key: string }>(fields: F[], r: Rules): { title: Section | null; fields: F[] }[] {
  let now = '';
  const of = new Map<string, string>();
  for (const k of r.order) { if (r.sections[k]) now = k; of.set(k, now); }
  return ['', ...r.order.filter((k) => r.sections[k])]
    .map((s) => ({ title: s ? r.sections[s] : null, fields: fields.filter((f) => (of.get(f.key) ?? '') === s) })).filter((g) => g.fields.length);
}

const cleanUsername = (s: string) => s.trim().replace(/^@/, '').toLowerCase();
function whatsappOk(s: string): boolean {
  return bdMobile(s) !== null || /^[1-9][0-9]{7,14}$/.test(digits(s).replace(/\D/g, '').replace(/^00/, ''));
}

function ownProblem(f: FieldDef & { required: boolean }, raw: string): string | null {
  const v = raw.trim();
  if (!v) return f.required ? 'Fill this in.' : null;
  switch (f.type) {
    case 'integer': return /^[+-]?\d+$/.test(digits(v)) ? null : 'Write a whole number.';
    case 'decimal': case 'currency': return /^[+-]?(\d+\.?\d*|\.\d+)$/.test(digits(v)) ? null : 'Write a number.';
    case 'rating': return /^[1-5]$/.test(v) ? null : 'Choose 1 to 5.';
    case 'phone': return bdMobile(v) ? null : 'This is not a Bangladesh mobile number.';
    case 'email': return EMAIL.test(v) ? null : 'This email does not look right.';
    case 'url': return /^(https?:\/\/)?[\w.-]+\.[a-z]{2,}(\/\S*)?$/i.test(v) ? null : 'This address does not look right.';
    case 'date': return /^\d{4}-\d{2}-\d{2}$/.test(v) ? null : 'Choose a date.';
    case 'text': return v.length > 500 ? 'This is too long.' : null;
    case 'long_text': return v.length > 5000 ? 'This is too long.' : null;
    default: return null;
  }
}

/** What is wrong, by field; own fields as `custom.key`. Empty when it can be saved. */
export function problems(v: Values, r: Rules, defs: FieldDef[], has: { courses: boolean; branches: boolean }): Record<string, string> {
  const p: Record<string, string> = {};
  const name = v.name.trim();
  if (!name) p.name = 'Write the name.'; else if (name.length > 120) p.name = 'This is too long.';
  if (!v.phone.trim() && (v.whatsapp_same || (!v.whatsapp_number.trim() && !v.whatsapp_username.trim()))) p.phone = 'A mobile number or WhatsApp is needed.';
  if (v.phone.trim() && !bdMobile(v.phone)) p.phone = 'This is not a Bangladesh mobile number.';
  if (!v.whatsapp_same) {
    if (v.whatsapp_number.trim() && !whatsappOk(v.whatsapp_number)) p.whatsapp_number = 'This WhatsApp number does not look right.';
    if (v.whatsapp_username.trim() && !/^(?=.*[a-z])[a-z0-9._]{3,35}$/.test(cleanUsername(v.whatsapp_username))) p.whatsapp_username = 'This WhatsApp name does not look right.';
  }
  for (const k of ['alt_phone', 'guardian_phone'] as const) if (v[k].trim() && !bdMobile(v[k])) p[k] = 'This is not a Bangladesh mobile number.';
  if (v.email.trim() && !EMAIL.test(v.email.trim())) p.email = 'This email does not look right.';
  if (v.notes.length > 5000) p.notes = 'This is too long.';
  for (const k of ['phone_intro', 'alt_phone_intro', 'guardian_phone_intro'] as const) if (v[k].trim().length > 200) p[k] = 'This is too long.';
  if (has.courses && isRequired(r, 'course') && !v.courses.length) p.course = 'Choose a course.';
  if (has.branches && isRequired(r, 'branch') && !v.branch_id) p.branch = 'Fill this in.';
  if (isRequired(r, 'guardian') && !v.guardian_name.trim() && !v.guardian_phone.trim()) p.guardian_name = 'Fill this in.';
  const need = { source: v.source_id, rating: v.rating, referred_by: v.referred_by, alt_phone: v.alt_phone, email: v.email, area: v.area, workplace: v.workplace, notes: v.notes };
  for (const [k, x] of Object.entries(need)) if (isRequired(r, k) && !x.trim()) p[k] = 'Fill this in.';
  return { ...p, ...ownProblems(v, r, defs) };
}

/** What is wrong in the institution's own fields alone. */
export function ownProblems(v: Values, r: Rules, defs: FieldDef[]): Record<string, string> {
  const p: Record<string, string> = {};
  for (const f of ownFields(defs, r, v)) { const bad = ownProblem(f, v.custom[f.key] ?? ''); if (bad) p[`custom.${f.key}`] = bad; }
  return p;
}

/** The row for the server: only what is filled for a new lead, everything for an edit. */
export function toRow(v: Values, edit: boolean): Record<string, string | null> {
  const row: Record<string, string | null> = { name: v.name.trim() };
  const put = (k: string, x: string) => { if (x.trim() || edit) row[k] = x.trim() || null; };
  put('phone', v.phone);
  if (v.whatsapp_same) {
    if (v.phone.trim() || edit) row.whatsapp_number = bdMobile(v.phone);
    if (edit) row.whatsapp_username = null;
  } else {
    put('whatsapp_number', v.whatsapp_number);
    put('whatsapp_username', cleanUsername(v.whatsapp_username));
  }
  put('rating', v.rating);
  if (v.source_id) row.source_id = v.source_id;
  for (const k of ['referred_by', 'alt_phone', 'email', 'area', 'workplace', 'guardian_name', 'guardian_phone', 'guardian_relation', 'notes', 'branch_id'] as const) put(k, v[k]);
  put('phone_intro', v.phone.trim() ? v.phone_intro : ''); // who is on a number goes with the number
  put('alt_phone_intro', v.alt_phone.trim() ? v.alt_phone_intro : '');
  put('guardian_phone_intro', v.guardian_phone.trim() ? v.guardian_phone_intro : '');
  return row;
}

function ownJson(f: FieldDef, raw: string): unknown {
  const v = raw.trim();
  if (!v) return null;
  switch (f.type) {
    case 'integer': case 'rating': case 'decimal': case 'currency': return Number(digits(v));
    case 'yes_no': return v === 'true';
    case 'multi_select': return v.split(',').map((x) => x.trim()).filter(Boolean);
    case 'phone': return bdMobile(v) ?? v;
    case 'url': return /^https?:\/\//.test(v) ? v : `https://${v}`;
    default: return v;
  }
}

/** The own values to save over what the lead holds, or null when nothing changed. Fields the form cannot show stay as they were. */
export function customToSave(v: Values, r: Rules, defs: FieldDef[], base: Json): Json | null {
  const out: Json = { ...base };
  for (const f of defs.filter(canFill)) {
    const x = r.clearHidden && !holds(r, f.key, v) ? null : ownJson(f, v.custom[f.key] ?? '');
    if (x === null) delete out[f.key]; else out[f.key] = x;
  }
  const flat = (o: Json) => JSON.stringify(Object.keys(o).sort().map((k) => [k, o[k]]));
  return flat(out) === flat(base) ? null : out;
}

export function valuesFrom(lead: Json, courses: string[]): Values {
  const s = (k: string) => (lead[k] == null ? '' : String(lead[k]));
  const own: Record<string, string> = {};
  for (const [k, x] of Object.entries((lead.custom ?? {}) as Json)) if (x != null && (typeof x !== 'object' || Array.isArray(x))) own[k] = Array.isArray(x) ? x.join(',') : String(x);
  const other = s('whatsapp_number') !== '' && s('whatsapp_number') !== s('phone');
  const v = { ...EMPTY, custom: own, courses, whatsapp_same: !other && !s('whatsapp_username'), whatsapp_number: other ? s('whatsapp_number') : '' };
  for (const k of Object.keys(EMPTY) as (keyof Values)[]) if (!['custom', 'courses', 'whatsapp_same', 'whatsapp_number'].includes(k)) (v as Json)[k] = s(k);
  return v;
}

/** After "Save and next": the source, courses, branch and WhatsApp switch stay. */
export const nextValues = (v: Values): Values => ({ ...EMPTY, courses: v.courses, source_id: v.source_id, branch_id: v.branch_id, whatsapp_same: v.whatsapp_same });

/** What the browser sent, made safe to read. */
export function readValues(x: unknown): Values {
  const o = (x && typeof x === 'object' ? x : {}) as Json;
  const v = { ...EMPTY } as Json;
  for (const k of Object.keys(EMPTY)) if (typeof (EMPTY as Json)[k] === 'string') v[k] = typeof o[k] === 'string' ? o[k] : '';
  v.whatsapp_same = o.whatsapp_same !== false;
  v.courses = Array.isArray(o.courses) ? o.courses.filter((c) => typeof c === 'string') : [];
  v.custom = Object.fromEntries(Object.entries((o.custom ?? {}) as Json).filter(([, c]) => typeof c === 'string'));
  return v as Values;
}

/** An own field's saved value to read: choices by their names, links only to numbers, mail and web pages. Null when there is nothing to show. */
export function ownShown(f: FieldDef, value: unknown, lang: 'en' | 'bn', t: (s: string) => string): { text: string; href?: string } | null {
  if (f.archived || value === null || value === undefined || value === '' || (typeof value === 'object' && !Array.isArray(value))) return null;
  const option = (k: unknown) => {
    const o = (f.config.options ?? []).find((x) => x.key === String(k));
    return (o && ((lang === 'bn' && o.label_bn) || o.label_en || o.label_bn)) || String(k);
  };
  const text = Array.isArray(value) ? value.map(option).join(', ') : String(value).trim();
  if (!text) return null;
  // a calculated value shows as the kind it gives; numbers without a long tail
  const type = f.type === 'formula' ? { money: 'currency', date: 'date', yes_no: 'yes_no', number: 'number' }[String(f.config.result_type)] : f.type;
  switch (type) {
    case 'number': return { text: String(Math.round(Number(value) * 100) / 100) };
    case 'yes_no': return { text: t(text === 'true' ? 'Yes' : 'No') };
    case 'dropdown': case 'multi_select': return { text: Array.isArray(value) ? text : option(value) };
    case 'rating': { const n = Math.min(5, Math.max(0, Math.round(Number(value) || 0))); return n ? { text: '★'.repeat(n) } : null; }
    case 'currency': return { text: `৳${Number(value).toLocaleString('en-IN', { maximumFractionDigits: 2 })}` };
    case 'date': {
      const d = new Date(`${text.slice(0, 10)}T00:00:00Z`);
      return { text: Number.isNaN(d.getTime()) ? text : new Intl.DateTimeFormat(lang === 'bn' ? 'bn-BD-u-nu-latn' : 'en-GB', { day: 'numeric', month: 'short', year: 'numeric', timeZone: 'UTC' }).format(d) };
    }
    case 'phone': return { text, href: `tel:${text}` };
    case 'email': return { text, href: `mailto:${text}` };
    case 'url': return /^https?:\/\//i.test(text) ? { text, href: text } : { text };
    default: return { text };
  }
}
