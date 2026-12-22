// The applicant's pages in Bangla or English (D353). Both texts stand side by side where they are used.

export type PageLang = 'bn' | 'en';
export type Say = (bn: string, en: string) => string;

export const PAGE_LANG = 'page_lang';
export const asPageLang = (v: string | null | undefined): PageLang => (v === 'en' ? 'en' : 'bn');
export const say = (lang: PageLang): Say => (bn, en) => (lang === 'en' ? en : bn);
/** The name in the page's language; the other one when it has none. */
export const nameIn = (lang: PageLang, x: { name?: string | null; name_bn?: string | null } | null | undefined): string =>
  (lang === 'en' ? x?.name || x?.name_bn : x?.name_bn || x?.name) ?? '';
