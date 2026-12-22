import { Card, Empty, ErrorNote, PageHeader } from '@/components/console/ui';
import { AdmitForm } from '@/components/web/AdmitForm';
import { serverSupabase } from '@/lib/supabase/server';
import { admitCourses, type AdmitInfo } from '@/lib/webAdmit';
import { valuesFrom } from '@/lib/webForm';
import { recordForm } from '@/lib/webFormData';
import { isId } from '@/lib/webLeads';
import { lookups } from '@/lib/webLookups';
import { getWebT, webState } from '@/lib/webSession';
import { batchesOf } from '../../admitActions';

export default async function Admit({ params }: { params: Promise<{ id: string }> }) {
  const { id } = await params;
  const state = await webState();
  const supabase = await serverSupabase();
  if (state.kind !== 'in' || !supabase) return null; // the layout says why
  const t = await getWebT();
  if (!isId(id)) return <ErrorNote message="Lead not found." />;
  const [got, form, own, had, papers, look] = await Promise.all([
    supabase.rpc('lead_get', { p_id: id }), supabase.rpc('admission_form', { p_lead_id: id }), recordForm('admission', 'student'),
    supabase.rpc('student_fields', { p_lead_id: id }), supabase.rpc('lead_papers', { p_lead_id: id }), lookups(state.member.institution_id),
  ]);
  const error = got.error?.message ?? form.error?.message ?? own.error ?? had.error?.message ?? papers.error?.message;
  if (error) return <ErrorNote message={error} />;
  const lead = (got.data as unknown as { lead?: { name: string | null; stage_id: string } }).lead;
  const kind = look.stages.find((s) => s.id === lead?.stage_id)?.kind;
  const info = form.data as unknown as AdmitInfo;
  const course = admitCourses(info).find((c) => c.interested)?.id ?? '';
  return (
    <main>
      <PageHeader title={t('Admit {0}', lead?.name || t('No name'))} subtitle={info.year && t('Year: {0}', info.year.name)} />
      {info.can_mark && (kind === 'open' || kind === 'lost') ? (
        <AdmitForm
          lead={id} info={info} rules={own.rules} defs={own.defs} own={valuesFrom({ custom: (had.data as unknown as { values: object | null }).values }, []).custom}
          first={{ course, batches: course ? await batchesOf(course, info.year?.id ?? null) : [] }} missing={Number((papers.data as unknown as { missing?: number } | null)?.missing) || 0}
        />
      ) : <Card><Empty title={t('You can\'t admit here')} hint={t('The lead is already admitted, its admission was cancelled, or marking admitted is not open for you.')} /></Card>}
    </main>
  );
}
