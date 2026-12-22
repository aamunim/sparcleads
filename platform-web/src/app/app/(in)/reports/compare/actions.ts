'use server';

import { revalidatePath } from 'next/cache';
import { serverSupabase } from '@/lib/supabase/server';
import { compareFrom } from '@/lib/webCompare';
import { isId } from '@/lib/webLeads';
import { getWebT, webState } from '@/lib/webSession';

/** Saves a comparison, new or over the person's own; the database checks who may compare and share. */
export async function saveCompare(input: { id: string | null; name: string; config: unknown; shared: boolean }): Promise<{ id: string } | { error: string }> {
  const t = await getWebT();
  const supabase = await serverSupabase();
  if ((await webState()).kind !== 'in' || !supabase) return { error: t('The website is not open for you') };
  const name = String(input.name).trim().slice(0, 80);
  if (!name) return { error: t('Give the report a name.') };
  const { data, error } = await supabase.rpc('saved_report_save', { p_id: (isId(input.id ?? undefined) ? input.id : null) as never, p_name: name, p_config: compareFrom(input.config) as never, p_shared: input.shared === true });
  if (error) return { error: t(error.message) };
  revalidatePath('/app/reports', 'layout');
  return { id: data as string };
}
