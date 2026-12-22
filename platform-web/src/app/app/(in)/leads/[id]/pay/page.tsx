import { Card, Empty, ErrorNote, PageHeader } from '@/components/console/ui';
import { PayForm } from '@/components/web/PayForm';
import { serverSupabase } from '@/lib/supabase/server';
import { recordForm } from '@/lib/webFormData';
import { isId } from '@/lib/webLeads';
import { canPay, type PayInfo } from '@/lib/webPay';
import { getWebT, webState } from '@/lib/webSession';

export default async function Pay({ params }: { params: Promise<{ id: string }> }) {
  const { id } = await params;
  const state = await webState();
  const supabase = await serverSupabase();
  if (state.kind !== 'in' || !supabase) return null; // the layout says why
  const t = await getWebT();
  if (!isId(id)) return <ErrorNote message="Lead not found." />;
  const [lead, fee, form] = await Promise.all([supabase.rpc('lead_get', { p_id: id }), supabase.rpc('lead_fee', { p_lead_id: id }), recordForm('payment', 'payment')]);
  const error = lead.error?.message ?? fee.error?.message ?? form.error;
  if (error) return <ErrorNote message={error} />;
  const info = fee.data as unknown as PayInfo;
  const name = (lead.data as unknown as { lead?: { name: string | null } }).lead?.name;
  return (
    <main>
      <PageHeader title={t('Payment from {0}', name || t('No name'))} />
      {canPay(info) ? <PayForm lead={id} info={info} rules={form.rules} defs={form.defs} /> : <Card><Empty title={t('You can\'t take a payment here')} hint={t('The lead is closed, its course has no fee list, or payments are not open for you.')} /></Card>}
    </main>
  );
}
