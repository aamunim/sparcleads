import Link from 'next/link';
import { Card, Empty, ErrorNote, PageHeader } from '@/components/console/ui';
import { ActForm } from '@/components/web/ActForm';
import { FeeTalkCard } from '@/components/web/FeeTalkCard';
import { taka } from '@/lib/consoleUi';
import { serverSupabase } from '@/lib/supabase/server';
import { canTalk, talkCourses, type Concession, type FeeInfo } from '@/lib/webFee';
import { isId, when } from '@/lib/webLeads';
import { timeZone } from '@/lib/webLookups';
import { getWebLang, getWebT, webState } from '@/lib/webSession';

export default async function FeeTalk({ params }: { params: Promise<{ id: string }> }) {
  const { id } = await params;
  const state = await webState();
  const supabase = await serverSupabase();
  if (state.kind !== 'in' || !supabase) return null; // the layout says why
  const [t, lang, tz] = await Promise.all([getWebT(), getWebLang(), timeZone(state.member.institution_id)]);
  if (!isId(id)) return <ErrorNote message="Lead not found." />;
  const [lead, fee] = await Promise.all([supabase.rpc('lead_get', { p_id: id }), supabase.rpc('lead_fee', { p_lead_id: id })]);
  const error = lead.error?.message ?? fee.error?.message;
  if (error) return <ErrorNote message={error} />;
  const info = fee.data as unknown as FeeInfo;
  const name = (lead.data as unknown as { lead?: { name: string | null } }).lead?.name || t('No name');
  const crumbs = <Link href={`/app/leads/${id}`}>{name}</Link>;
  if (!info.enabled || !info.can_use) return <main><PageHeader crumbs={crumbs} title={t('Fee talk with {0}', name)} /><Card><Empty title={t('Fee discounts are not open for you')} /></Card></main>;
  const open = canTalk(info);
  const ready = await Promise.all(info.negotiations.map(async (n) => (open && n.status === 'open' ? (await supabase.rpc('concessions_for', { p_neg_id: n.id })).data : null)));
  const left = talkCourses(info);
  return (
    <main>
      <PageHeader crumbs={crumbs} title={t('Fee talk with {0}', name)} />
      {!open && info.negotiations.length > 0 && <p className="muted">{t('The fee talk is not open here: the lead is closed or admitted, or you can only look.')}</p>}
      {info.negotiations.map((n, i) => (
        <FeeTalkCard key={n.id} x={n} info={info} lead={id} open={open && n.status === 'open'} concessions={(ready[i] ?? []) as unknown as Concession[]} t={t} lang={lang} at={(iso) => when(iso, lang, tz)} />
      ))}
      {open && left.length > 0 && (
        <Card title={t('Start a fee talk')}>
          <ActForm back={`/app/leads/${id}/fee`} className="row">
            <input type="hidden" name="id" value={id} /><input type="hidden" name="do" value="fee_start" />
            <select name="value" required aria-label={t('Course')} defaultValue={left.find((c) => c.mine)?.id ?? ''}>
              <option value="">{t('Not chosen')}</option>
              {left.map((c) => <option key={c.id} value={c.id}>{(lang === 'bn' && c.name_bn) || c.name} · {taka(c.total)}</option>)}
            </select>
            <button type="submit">{t('Start')}</button>
          </ActForm>
        </Card>
      )}
      {!info.negotiations.length && !(open && left.length) && (
        <Card><Empty title={t('No fee talk yet')} hint={open ? t('No course has a fee list yet. An admin can add one in the app: Settings → Course fees.') : t('The fee talk is not open here: the lead is closed or admitted, or you can only look.')} /></Card>
      )}
    </main>
  );
}
