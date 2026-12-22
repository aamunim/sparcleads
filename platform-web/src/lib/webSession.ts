import { cookies } from 'next/headers';
import { redirect } from 'next/navigation';
import { cache } from 'react';
import { LANG_COOKIE, makeT, type Lang, type T } from './consoleText';
import { serverSupabase } from './supabase/server';
import { wordsFrom, type Terms, type Words } from './termWords';
import { asTheme, enterable, THEME_COOKIE, type Boot, type Membership, type Theme } from './web';

// The institutions' website, server side (D338): who is signed in, and in which institution.

/** Bangla unless the person chose English, as in the app. */
export async function getWebLang(): Promise<Lang> {
  return (await cookies()).get(LANG_COOKIE)?.value === 'en' ? 'en' : 'bn';
}

export async function getWebTheme(): Promise<Theme> {
  return asTheme((await cookies()).get(THEME_COOKIE)?.value);
}

/** The words this institution renamed (Settings → Words in the app). Without them the pages still work. Once per request. */
export const webWords = cache(async (): Promise<Words | null> => {
  const { data } = (await (await serverSupabase())?.rpc('get_terms')) ?? { data: null };
  return wordsFrom(data as unknown as Terms | null);
});

/** Texts of a page inside an institution, with its own words. */
export async function getWebT(): Promise<T> {
  const [lang, words] = await Promise.all([getWebLang(), webWords()]);
  return makeT(lang, words);
}

/** Texts before an institution is entered. */
export async function getPlainT(): Promise<T> {
  return makeT(await getWebLang());
}

export type WebState =
  | { kind: 'no_server' }
  | { kind: 'error'; message: string }
  | { kind: 'closed'; name: string; addOn: boolean; more: boolean }
  | { kind: 'in'; boot: Boot; member: Membership; email: string; more: boolean; students: boolean; discounts: boolean; reports: boolean };

/** Signed in, second step done, institution chosen, website open for this person. Sends them to the missing step. Once per request. */
export const webState = cache(async (): Promise<WebState> => {
  const supabase = await serverSupabase();
  if (!supabase) return { kind: 'no_server' };
  const { data: { user } } = await supabase.auth.getUser();
  if (!user) redirect('/app/login');
  const { data, error } = await supabase.rpc('boot_info');
  if (error) return { kind: 'error', message: error.message };
  const boot = data as unknown as Boot | null;
  if (!boot) return { kind: 'error', message: 'This account has no profile yet. Open the app once, then come back.' };
  const member = enterable(boot).find((m) => m.institution_id === boot.current_institution_id);
  if (!member) redirect('/app/choose');
  const { data: second, error: secondError } = await supabase.rpc('mfa_satisfied');
  if (secondError) return { kind: 'error', message: secondError.message };
  if (!second) redirect('/app/code');
  if (boot.profile.must_change_password) redirect('/app/password');
  const { data: web, error: webError } = await supabase.rpc('web_access_info');
  if (webError) return { kind: 'error', message: webError.message };
  const access = web as unknown as { web_enabled: boolean; allowed: boolean };
  const more = enterable(boot).length > 1;
  if (!access.allowed) return { kind: 'closed', name: member.name, addOn: access.web_enabled, more };
  const [{ data: students }, { data: reports }, { data: discounts }] = await Promise.all([supabase.rpc('can_see_students'), supabase.rpc('can_see_reports'), supabase.rpc('can_use_fees')]);
  return { kind: 'in', students: students === true, discounts: discounts === true, reports: reports === true, boot, member, email: user.email ?? '', more };
});
