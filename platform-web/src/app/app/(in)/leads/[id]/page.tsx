import Link from 'next/link';
import { redirect } from 'next/navigation';
import { Card, PageHeader } from '@/components/console/ui';
import { LeadBody, readLead } from '@/components/web/LeadDetail';
import { isId } from '@/lib/webLeads';
import { lookups } from '@/lib/webLookups';
import { getWebLang, getWebT, webState } from '@/lib/webSession';

// One lead on its own page.
export default async function WebLead({ params }: { params: Promise<{ id: string }> }) {
  const state = await webState();
  if (state.kind !== 'in') return null; // the layout says why
  const { id } = await params;
  const t = await getWebT();
  const lang = await getWebLang();
  const [lead, look] = await Promise.all([isId(id) ? readLead(id) : { error: 'This lead no longer exists.' }, lookups(state.member.institution_id)]);
  const crumbs = <Link href="/app/leads">{t('Leads')}</Link>;
  if ('error' in lead) return <main><PageHeader crumbs={crumbs} title={t('Lead')} /><p role="alert" className="error">{t(lead.error)}</p></main>;
  if (lead.got.lead.id !== id) redirect(`/app/leads/${lead.got.lead.id}`); // merged into another
  return (
    <main>
      <PageHeader crumbs={crumbs} title={lead.got.lead.name || t('No name')} actions={lead.got.can_edit && <Link className="btn secondary" href={`/app/leads/${id}/edit`}>{t('Edit')}</Link>} />
      <Card><LeadBody data={lead} look={look} t={t} lang={lang} back={`/app/leads/${id}`} /></Card>
    </main>
  );
}
