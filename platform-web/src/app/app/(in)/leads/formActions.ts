'use server';

import { revalidatePath } from 'next/cache';
import { serverSupabase } from '@/lib/supabase/server';
import { bdMobile } from '@/lib/publicForm';
import { customToSave, problems, readValues, toRow } from '@/lib/webForm';
import { leadForm } from '@/lib/webFormData';
import { isId } from '@/lib/webLeads';
import { lookups } from '@/lib/webLookups';
import { getWebT, webState } from '@/lib/webSession';

export type Same = { id: string; name: string | null; phone: string | null; stage: string; owner: string | null; can_open: boolean };
export type Saved = { id: string } | { error: string; fields?: Record<string, string> } | { same: Same[] };

async function sameContact(phone: string, whatsapp: string, username: string, except: string | null): Promise<Same[]> {
  const supabase = await serverSupabase();
  const { data } = await supabase!.rpc('find_leads_by_contact', {
    p_phone: (bdMobile(phone) ?? null) as never, p_whatsapp: (whatsapp || null) as never, p_username: (username || null) as never, p_exclude: except as never,
  });
  return (data ?? []) as unknown as Same[];
}

/** Leads that already have this number, while it is being typed. */
export async function findSame(phone: string, whatsapp: string, username: string, except: string | null): Promise<Same[]> {
  if ((await webState()).kind !== 'in') return [];
  return sameContact(String(phone), String(whatsapp), String(username), isId(except ?? undefined) ? except : null);
}

/** Saves a new or changed lead. Checked again here with the institution's own form; the database has the last word. */
export async function saveLead(input: { values: unknown; request: string; anyway: boolean; lead?: { id: string; version: number } }): Promise<Saved> {
  const t = await getWebT();
  const state = await webState();
  const supabase = await serverSupabase();
  if (state.kind !== 'in' || !supabase) return { error: t('The website is not open for you') };
  const edit = input.lead;
  if (!isId(input.request) || (edit && (!isId(edit.id) || !Number.isInteger(edit.version)))) return { error: t('Lead not found.') };
  const v = readValues(input.values);
  const [form, look] = await Promise.all([leadForm(!!edit), lookups(state.member.institution_id)]);
  if (form.error) return { error: t(form.error) };
  const bad = problems(v, form.rules, form.defs, { courses: look.courses.some((c) => c.is_active), branches: form.branches.length > 1 });
  if (Object.keys(bad).length) return { error: t('Some fields need a look.'), fields: bad };
  const row: Record<string, unknown> = toRow(v, !!edit);
  if (!edit) {
    if (!input.anyway) {
      const same = await sameContact(v.phone, v.whatsapp_same ? '' : v.whatsapp_number, v.whatsapp_same ? '' : v.whatsapp_username, null);
      if (same.length) return { same };
    }
    const own = customToSave(v, form.rules, form.defs, {});
    if (own) row.custom = own;
    const { data, error } = await supabase.rpc('create_lead', { p_row: row as never, p_course_ids: v.courses, p_tag_ids: [], p_request_id: input.request });
    if (error) return { error: t(error.message) };
    revalidatePath('/app', 'layout');
    return { id: String(data) };
  }
  const { data: got, error: gone } = await supabase.rpc('lead_get', { p_id: edit.id });
  const old = got as unknown as { lead?: Record<string, unknown>; courses?: string[] } | null;
  if (gone || !old?.lead) return { error: t(gone?.message ?? 'Lead not found.') };
  if (old.lead.source_id) delete row.source_id; // the first source stays
  const own = customToSave(v, form.rules, form.defs, (old.lead.custom ?? {}) as Record<string, unknown>);
  if (own) row.custom = own;
  const changed = [...v.courses].sort().join() !== [...(old.courses ?? [])].sort().join();
  const { data, error } = await supabase.rpc('update_lead', {
    p_id: edit.id, p_changes: row as never, p_version: edit.version, p_course_ids: (changed ? v.courses : null) as never, p_tag_ids: null as never,
  });
  if (error) return { error: t(error.message) };
  const r = data as { conflict?: boolean; by?: string | null } | null;
  if (r?.conflict) return { error: r.by ? t('{0} changed this lead just now. Open it again to see the change, then edit.', r.by) : t('Somebody changed this lead just now. Open it again to see the change, then edit.') };
  revalidatePath('/app', 'layout');
  return { id: edit.id };
}
