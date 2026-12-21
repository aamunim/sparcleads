'use server';

import { redirect } from 'next/navigation';
import { revalidatePath } from 'next/cache';
import { serverSupabase } from '@/lib/supabase/server';
import { articleFromForm, tipFromForm, tourFromForm, tourProblem } from '@/lib/helpEditor';

// The help editor (D292): save an article, a tip or a tour; the server checks both languages and the steps.
export async function saveHelp(form: FormData): Promise<void> {
  const kind = String(form.get('kind') ?? '');
  const get = (k: string) => form.getAll(k).map(String);
  const row = kind === 'article' ? articleFromForm(get) : kind === 'tip' ? tipFromForm(get) : tourFromForm(get);
  const key = String(row.key ?? row.tip_key ?? '');
  let msg = kind === 'tour' ? tourProblem(row) : null;
  const supabase = await serverSupabase();
  if (!msg && supabase) {
    const { error } = await supabase.rpc('platform_help_save', { p_kind: kind, p_row: row as never });
    msg = error ? error.message : 'Saved.';
  }
  revalidatePath('/console/help');
  const tab = kind === 'article' ? 'articles' : `${kind}s`;
  const back = msg === 'Saved.' ? `tab=${tab}` : `tab=${tab}&edit=${encodeURIComponent(key)}`;
  redirect(`/console/help?${back}&msg=${encodeURIComponent(msg ?? 'Saved.')}`);
}
