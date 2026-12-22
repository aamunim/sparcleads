import { cookies } from 'next/headers';
import { asPageLang, PAGE_LANG, type PageLang } from './pageLang';

/** Bangla unless this browser chose English. */
export async function getPageLang(): Promise<PageLang> {
  return asPageLang((await cookies()).get(PAGE_LANG)?.value);
}
