import { cookies } from 'next/headers';
import { asLang, LANG_COOKIE, makeT, type Lang, type T } from './consoleText';

/** The language this person chose in the console (server side). */
export async function getLang(): Promise<Lang> {
  return asLang((await cookies()).get(LANG_COOKIE)?.value);
}

export async function getT(): Promise<T> {
  return makeT(await getLang());
}
