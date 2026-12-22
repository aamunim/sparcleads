import { BN } from './consoleBn';

// The console in two languages (D327). The English text is the key, so a text without a Bangla one still shows.

export type Lang = 'en' | 'bn';
export type T = (en: string, ...args: unknown[]) => string;

export const LANG_COOKIE = 'console_lang';

export const asLang = (value: string | null | undefined): Lang => (value === 'bn' ? 'bn' : 'en');

/** "{0} of {1}" with its values; in Bangla when there is one. */
export function translate(lang: Lang, en: string, ...args: unknown[]): string {
  // A value from the database ("high_school") reads better with a space when it has no text of its own.
  const text = (lang === 'bn' && BN[en]) || (/^[a-z]+(_[a-z]+)+$/.test(en) ? en.replace(/_/g, ' ') : en);
  return args.length ? text.replace(/\{(\d)\}/g, (_, i) => String(args[Number(i)] ?? '')) : text;
}

export const makeT = (lang: Lang): T => (en, ...args) => translate(lang, en, ...args);
