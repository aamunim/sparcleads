'use server';

import { revalidatePath } from 'next/cache';
import { serverSupabase } from '@/lib/supabase/server';
import { admitArgs, admitProblems, readAdmit, type AdmitInfo, type Batch } from '@/lib/webAdmit';
import { recordForm } from '@/lib/webFormData';
import { isId } from '@/lib/webLeads';
import { timeZone } from '@/lib/webLookups';
import { getWebT, webState } from '@/lib/webSession';

/** The batches of a class with their free seats, in the lead's year. */
export async function batchesOf(course: string, year: string | null): Promise<Batch[]> {
  const supabase = await serverSupabase();
  if ((await webState()).kind !== 'in' || !supabase || !isId(course)) return [];
  const { data } = await supabase.rpc('admission_batches', { p_course_id: course, p_year_id: (isId(year ?? undefined) ? year : null) as never });
  return (data ?? []) as unknown as Batch[];
}

/** The student ID the next admission would get; nothing is used up by asking. */
export async function nextRef(course: string, batch: string, section: string): Promise<{ ref?: string; message?: string }> {
  const t = await getWebT();
  const supabase = await serverSupabase();
  if ((await webState()).kind !== 'in' || !supabase || !isId(course)) return {};
  const { data } = await supabase.rpc('preview_student_ref', { p_course_id: course, p_batch_id: (isId(batch) ? batch : null) as never, p_section_id: (isId(section) ? section : null) as never });
  const r = data as unknown as { ref?: string; message?: string } | null;
  return { ref: r?.ref, message: r?.message && t(r.message) };
}

/** Marks the lead admitted. The database holds the last seat and the paper rule. */
export async function admit(input: { lead: string; values: unknown }): Promise<{ done: string } | { error: string; fields?: Record<string, string> }> {
  const t = await getWebT();
  const state = await webState();
  const supabase = await serverSupabase();
  if (state.kind !== 'in' || !supabase) return { error: t('The website is not open for you') };
  if (!isId(input.lead)) return { error: t('Lead not found.') };
  const v = readAdmit(input.values);
  const [form, own, had, tz] = await Promise.all([
    supabase.rpc('admission_form', { p_lead_id: input.lead }), recordForm('admission', 'student'), supabase.rpc('student_fields', { p_lead_id: input.lead }), timeZone(state.member.institution_id),
  ]);
  const gone = form.error?.message ?? own.error ?? had.error?.message;
  if (gone) return { error: t(gone) };
  const info = form.data as unknown as AdmitInfo;
  const batches = v.batch_id ? await batchesOf(v.course_id, info.year?.id ?? null) : [];
  const bad = admitProblems(v, info, batches, own.rules, own.defs);
  if (Object.keys(bad).length) return { error: t('Some fields need a look.'), fields: bad };
  const values = (had.data as unknown as { values: Record<string, unknown> | null }).values ?? {};
  const { data, error } = await supabase.rpc('mark_admitted', admitArgs(input.lead, v, info, batches, own.rules, own.defs, values, tz) as never);
  if (error) return { error: t(error.message) };
  revalidatePath('/app', 'layout');
  const r = data as unknown as { student_ref: string | null; place: string };
  return { done: [t('Admitted into {0}.', r.place), r.student_ref && t('Student ID: {0}', r.student_ref)].filter(Boolean).join(' ') };
}
