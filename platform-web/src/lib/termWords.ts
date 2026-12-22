// The institution's renamed words (D246) on its website (D344): the same rules as the app's TermWords.kt.
// Whole words only, longest first, in one pass, so a renamed word is never renamed again. English keeps the case and
// the plural; Bangla matches from the start of a word and keeps the ending (লিডের → ছাত্রের). "Team lead" stays.

export type Terms = Record<string, { en: string; en_plural: string | null; bn: string; overridden: boolean }>;
/** [word as in our texts, key, new word], for the browser and the server alike. */
export type Words = { en: [string, string, string][]; bn: [string, string, string][] };

export const TERM_DEFAULTS: Record<string, [en: string, plural: string, bn: string]> = {
  'term.lead': ['Lead', 'Leads', 'লিড'],
  'term.applicant': ['Applicant', 'Applicants', 'আবেদনকারী'],
  'term.student': ['Student', 'Students', 'শিক্ষার্থী'],
  'term.guardian': ['Guardian', 'Guardians', 'অভিভাবক'],
  'term.counsellor': ['Counsellor', 'Counsellors', 'কাউন্সেলর'],
  'term.course': ['Course', 'Courses', 'কোর্স'],
  'term.batch': ['Batch', 'Batches', 'ব্যাচ'],
  'term.section': ['Section', 'Sections', 'সেকশন'],
  'term.branch': ['Branch', 'Branches', 'শাখা'],
  'term.roll': ['Roll', 'Rolls', 'রোল'],
  'term.stage': ['Stage', 'Stages', 'ধাপ'],
  'term.not_now': ['Not now', 'Not now', 'এখন না'],
  'term.admission': ['Admission', 'Admissions', 'ভর্তি'],
};

/** What is renamed; null when nothing is. */
export function wordsFrom(terms: Terms | null | undefined): Words | null {
  const w: Words = { en: [], bn: [] };
  for (const [key, t] of Object.entries(terms ?? {})) {
    const d = TERM_DEFAULTS[key];
    if (!d || !t.overridden) continue;
    const en = (t.en ?? '').trim();
    if (en && en !== d[0]) w.en.push([d[0].toLowerCase(), key, en]);
    const plural = (t.en_plural ?? '').trim() || (en && en !== d[0] ? `${en}s` : '');
    if (plural && plural !== d[1] && d[1] !== d[0]) w.en.push([d[1].toLowerCase(), key, plural]);
    const bn = (t.bn ?? '').trim();
    if (bn && bn !== d[2]) w.bn.push([d[2], key, bn]);
  }
  return w.en.length || w.bn.length ? w : null;
}

const escape = (s: string) => s.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
const any = (xs: Words['en']) => xs.map((x) => x[0]).sort((a, b) => b.length - a.length).map(escape).join('|');

function sameCase(match: string, to: string): string {
  if (match.length > 1 && match === match.toUpperCase()) return to.toUpperCase();
  const first = match[0] === match[0].toUpperCase() ? to[0].toUpperCase() : to[0].toLowerCase();
  return first + to.slice(1);
}

export function replacer(w: Words | null | undefined): (text: string) => string {
  if (!w) return (text) => text;
  const en = w.en.length ? new RegExp(`\\b(?:${any(w.en)})\\b`, 'gi') : null;
  const bn = w.bn.length ? new RegExp(`(?<![\\u0980-\\u09FF])(?:${any(w.bn)})`, 'g') : null;
  const enTo = new Map(w.en.map(([from, key, to]) => [from, { key, to }]));
  const bnTo = new Map(w.bn.map(([from, key, to]) => [from, { key, to }]));
  return (text) => {
    let out = text;
    if (en) out = out.replace(en, (m, at: number, all: string) => {
      const x = enTo.get(m.toLowerCase())!;
      return x.key === 'term.lead' && all.slice(0, at).toLowerCase().endsWith('team ') ? m : sameCase(m, x.to);
    });
    if (bn) out = out.replace(bn, (m, at: number, all: string) => {
      const x = bnTo.get(m)!;
      return x.key === 'term.lead' && (all.slice(at + m.length).startsWith('ার') || all.slice(0, at).endsWith('টিম ')) ? m : x.to;
    });
    return out;
  };
}
