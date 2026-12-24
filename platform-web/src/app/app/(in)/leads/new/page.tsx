import { Card, Empty, ErrorNote, PageHeader } from '@/components/console/ui';
import { LeadForm } from '@/components/web/LeadForm';
import { serverSupabase } from '@/lib/supabase/server';
import { EMPTY } from '@/lib/webForm';
import { leadForm } from '@/lib/webFormData';
import { itemName, lookups, worksIn } from '@/lib/webLookups';
import { getWebLang, getWebT, webState } from '@/lib/webSession';

// Add a lead (§2.10) with the institution's own form.
export default async function NewLead() {
  const state = await webState();
  const supabase = await serverSupabase();
  if (state.kind !== 'in' || !supabase) return null; // the layout says why
  const t = await getWebT();
  const lang = await getWebLang();
  const [{ data: may }, form, look] = await Promise.all([supabase.rpc('has_permission', { p_perm: 'leads.create' }), leadForm(false), lookups(state.member.institution_id)]);
  if (!may) return <main><Card><Empty title={t('Your role cannot add leads.')} /></Card></main>;
  if (form.error) return <ErrorNote message={form.error} retry="/app/leads/new" />;
  const pick = (xs: typeof look.sources) => xs.filter((x) => x.is_active).map((x) => ({ id: x.id, name: itemName(x, lang) }));
  const courses = pick(look.courses.filter((c) => worksIn(form.mine, c.branch_id)));
  return (
    <main>
      <PageHeader title={t('Add a lead')} />
      <LeadForm start={{ ...EMPTY, courses: courses.length === 1 ? [courses[0].id] : [] }} rules={form.rules} defs={form.defs} courses={courses} sources={pick(look.sources)} branches={form.branches} asksBranch={form.asksBranch} />
    </main>
  );
}
