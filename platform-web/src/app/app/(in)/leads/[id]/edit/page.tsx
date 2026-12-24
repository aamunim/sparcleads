import { Card, Empty, ErrorNote, PageHeader } from '@/components/console/ui';
import { LeadForm } from '@/components/web/LeadForm';
import { serverSupabase } from '@/lib/supabase/server';
import { valuesFrom } from '@/lib/webForm';
import { leadForm } from '@/lib/webFormData';
import { isId } from '@/lib/webLeads';
import { itemName, lookups, worksIn } from '@/lib/webLookups';
import { getWebLang, getWebT, webState } from '@/lib/webSession';

export default async function EditLead({ params }: { params: Promise<{ id: string }> }) {
  const { id } = await params;
  const state = await webState();
  const supabase = await serverSupabase();
  if (state.kind !== 'in' || !supabase) return null; // the layout says why
  const t = await getWebT();
  const lang = await getWebLang();
  if (!isId(id)) return <ErrorNote message="Lead not found." />;
  const [{ data, error }, form, look] = await Promise.all([supabase.rpc('lead_get', { p_id: id }), leadForm(true), lookups(state.member.institution_id)]);
  const got = data as unknown as { lead: Record<string, unknown> | null; courses: string[]; can_edit: boolean } | null;
  if (error || form.error || !got?.lead) return <ErrorNote message={error?.message ?? form.error ?? 'Lead not found.'} />;
  if (!got.can_edit) return <main><Card><Empty title={t('You can look at this lead, not change it.')} /></Card></main>;
  const kept = (xs: typeof look.sources, ids: unknown[]) => xs.filter((x) => x.is_active || ids.includes(x.id)).map((x) => ({ id: x.id, name: itemName(x, lang) }));
  return (
    <main>
      <PageHeader title={t('Edit {0}', String(got.lead.name || t('No name')))} />
      <LeadForm
        start={valuesFrom(got.lead, got.courses ?? [])} rules={form.rules} defs={form.defs} courses={kept(look.courses.map((c) => ({ ...c, is_active: c.is_active && worksIn(form.mine, c.branch_id) })), got.courses ?? [])}
        sources={kept(look.sources, [got.lead.source_id])} branches={form.branches} asksBranch={form.asksBranch}
        edit={{ id, version: Number(got.lead.version), sourceFixed: !!got.lead.source_id }}
      />
    </main>
  );
}
