'use server';

import { revalidatePath } from 'next/cache';
import { serverSupabase } from '@/lib/supabase/server';
import { configFrom } from '@/lib/webBuilder';
import { isId } from '@/lib/webLeads';
import { getWebT, webState } from '@/lib/webSession';

/** Saves a report, new or over the person's own; the database checks who may share. */
export async function saveReport(input: { id: string | null; name: string; config: unknown; shared: boolean }): Promise<{ id: string } | { error: string }> {
  const t = await getWebT();
  const supabase = await serverSupabase();
  if ((await webState()).kind !== 'in' || !supabase) return { error: t('The website is not open for you') };
  const { data, error } = await supabase.rpc('builder_save', { p_id: (isId(input.id ?? undefined) ? input.id : null) as never, p_name: String(input.name).slice(0, 200), p_config: configFrom(input.config) as never, p_shared: input.shared === true });
  if (error) return { error: t(error.message) };
  revalidatePath('/app/reports', 'layout');
  return { id: data as string };
}

export async function deleteReport(id: string): Promise<{ error: string } | null> {
  const t = await getWebT();
  const supabase = await serverSupabase();
  if ((await webState()).kind !== 'in' || !supabase || !isId(id)) return { error: t('The website is not open for you') };
  const { error } = await supabase.rpc('saved_report_delete', { p_id: id });
  if (error) return { error: t(error.message) };
  revalidatePath('/app/reports', 'layout');
  return null;
}
