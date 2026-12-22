'use server';

import { revalidatePath } from 'next/cache';
import { serverSupabase } from '@/lib/supabase/server';
import { recordForm } from '@/lib/webFormData';
import { isId } from '@/lib/webLeads';
import { timeZone } from '@/lib/webLookups';
import { payProblems, payRow, readPay, type PayInfo } from '@/lib/webPay';
import { getWebT, webState } from '@/lib/webSession';

/** Takes a payment. The same request sent twice takes the money once; the database checks everything again. */
export async function takePayment(input: { lead: string; request: string; values: unknown }): Promise<{ id: string } | { error: string; fields?: Record<string, string> }> {
  const t = await getWebT();
  const state = await webState();
  const supabase = await serverSupabase();
  if (state.kind !== 'in' || !supabase) return { error: t('The website is not open for you') };
  if (!isId(input.lead) || !isId(input.request)) return { error: t('Lead not found.') };
  const v = readPay(input.values);
  const [{ data, error: gone }, form, tz] = await Promise.all([
    supabase.rpc('lead_fee', { p_lead_id: input.lead }), recordForm('payment', 'payment'), timeZone(state.member.institution_id),
  ]);
  if (gone || form.error) return { error: t((gone?.message ?? form.error)!) };
  const info = data as unknown as PayInfo;
  const bad = payProblems(v, info, form.rules, form.defs);
  // a second try after a lost answer: the due is already less, and the database answers with the first receipt
  if (bad.amount === 'This is more than what is due.') delete bad.amount;
  if (Object.keys(bad).length) return { error: t('Some fields need a look.'), fields: bad };
  const r = await supabase.rpc('record_payment', { p_lead_id: input.lead, p: payRow(v, info, form.rules, form.defs, tz, input.request) as never });
  if (r.error) return { error: t(r.error.message) };
  revalidatePath('/app', 'layout');
  return { id: (r.data as unknown as { id: string }).id };
}
