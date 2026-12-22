import { BN } from './consoleBn';
import { ERRORS_BN } from './consoleErrorsBn';
import { replacer, type Words } from './termWords';
import { WEB_BN } from './webBn';

// The console in two languages (D327). The English text is the key, so a text without a Bangla one still shows.

export type Lang = 'en' | 'bn';
export type T = (en: string, ...args: unknown[]) => string;

export const LANG_COOKIE = 'console_lang';

export const asLang = (value: string | null | undefined): Lang => (value === 'bn' ? 'bn' : 'en');

const escape = (s: string) => s.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
let patterns: [RegExp, string][] | null = null;

/** The Bangla of an error the database answered with, its values put in place; null when it is not a known one. */
export function errorBn(message: string): string | null {
  patterns ??= ERRORS_BN.map(([en, bn]) => [new RegExp(`^${en.split(/\{\d\}/).map(escape).join('(.+?)')}$`), bn]);
  for (const [pattern, bn] of patterns) {
    const m = pattern.exec(message);
    if (m) return bn.replace(/\{(\d)\}/g, (_, i) => m[Number(i) + 1] ?? '');
  }
  return null;
}

/** "{0} of {1}" with its values; in Bangla when there is one. */
export function translate(lang: Lang, en: string, ...args: unknown[]): string {
  return fill(textOf(lang, en), args);
}

const fill = (text: string, args: unknown[]) => (args.length ? text.replace(/\{(\d)\}/g, (_, i) => String(args[Number(i)] ?? '')) : text);

function textOf(lang: Lang, en: string): string {
  // A value from the database ("high_school") reads better with a space when it has no text of its own.
  return (lang === 'bn' && (BN[en] ?? WEB_BN[en] ?? errorBn(en))) || (/^[a-z]+(_[a-z]+)+$/.test(en) ? en.replace(/_/g, ' ') : en);
}

/** `words`: what the institution renamed; put in before the values, so that nobody's name changes. */
export function makeT(lang: Lang, words?: Words | null): T {
  const named = replacer(words);
  return (en, ...args) => fill(named(textOf(lang, en)), args);
}
