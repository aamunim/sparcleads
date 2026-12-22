'use server';

import { revalidatePath } from 'next/cache';
import { serverSupabase } from '@/lib/supabase/server';
import { actFrom, outcome, readyStage } from '@/lib/webActs';
import { waits } from '@/lib/webFee';
import { isId } from '@/lib/webLeads';
import { timeZone } from '@/lib/webLookups';
import { getWebLang, getWebT, webState } from '@/lib/webSession';

/** One change to one or more leads. The database decides what this person may do. */
export async function changeLeads(form: FormData): Promise<{ error: string } | { done: string }> {
  const t = await getWebT();
  const state = await webState();
  const supabase = await serverSupabase();
  if (state.kind !== 'in' || !supabase) return { error: t('The website is not open for you') };
  const act = actFrom({
    get: (k) => { const v = form.get(k); return typeof v === 'string' ? v : ''; },
    ids: [...new Set(form.getAll('id').map(String))].filter(isId),
    timeZone: await timeZone(state.member.institution_id),
  });
  if ('error' in act) return { error: t(act.error) };
  const { data, error } = await supabase.rpc(act.fn as never, act.args as never);
  if (error) return { error: t(error.message) };
  const lists = ['add_lead_note', 'bulk_set_rating', 'bulk_tags', 'bulk_move_lead_stage', 'hand_over_leads'].includes(act.fn);
  const r = lists ? outcome(data) : null;
  if (r && r.done === 0) return { error: r.error ? t(r.error) : t('Nothing changed: you can\'t change these leads, or they are already so.') };
  revalidatePath('/app', 'layout');
  if (['request_discount', 'request_concession'].includes(act.fn) && waits(data)) return { done: t('Sent for approval. You get a message when it is answered.') };
  const ready = ['set_lead_paper', 'paper_file_review'].includes(act.fn) ? readyStage(data) : null;
  if (ready) return { done: `${t(act.done)} ${t('All papers are in. The lead can go to “{0}”.', ((await getWebLang()) === 'bn' && ready.name_bn) || ready.name)}` };
  return { done: act.bulk && r ? [t(act.done), t('{0} leads', r.done), r.skipped ? t('{0} left out.', r.skipped) : ''].filter(Boolean).join(' ') : t(act.done) };
}
