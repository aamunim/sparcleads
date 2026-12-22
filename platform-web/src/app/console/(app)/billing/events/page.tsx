import { dhakaTime, gatewayRef } from '@/lib/console';
import { serverSupabase } from '@/lib/supabase/server';
import { Card, Empty, ErrorNote, PageHeader, Pill } from '@/components/console/ui';
import { getT } from '@/lib/consoleLang';

type GatewayEvent = { kind: 'start' | 'finish' | 'error'; detail: Record<string, unknown>; at: string };

const KIND_TONE = { start: 'info', finish: 'ok', error: 'danger' } as const;

// Gateway log (D285): every start, finish and error a payment gateway sent for one reference, oldest first.
export default async function GatewayEventsPage({ searchParams }: { searchParams: Promise<{ ref?: string }> }) {
  const t = await getT();
  const ref = gatewayRef((await searchParams).ref);
  const supabase = await serverSupabase();
  let events: GatewayEvent[] = [];
  if (ref) {
    const { data, error } = await supabase!.rpc('platform_gateway_events', { p_ref: ref });
    if (error) return <ErrorNote message={error.message} retry="/console/billing/events" />;
    events = (data ?? []) as unknown as GatewayEvent[];
  }
  return (
    <main>
      <PageHeader
        crumbs={<a href="/console/billing">{t('Billing & invoices')}</a>}
        title={t('Gateway log')}
        subtitle={t('What bKash or another gateway sent for one payment. Paste the reference from an invoice or from the institution.')}
      />
      <form className="row" action="/console/billing/events">
        <input name="ref" defaultValue={ref ?? ''} placeholder={t('Payment reference, for example TRX…')} required maxLength={200} aria-label={t('Payment reference')} />
        <button type="submit">{t('Show')}</button>
      </form>
      {ref && (
        <Card title={t('Reference {0}', ref)}>
          {events.length === 0 ? <Empty title={t('Nothing logged for this reference')} hint={t('Check the reference, or the payment never reached the gateway.')} /> : (
            <ul className="timeline">
              {events.map((e, i) => (
                <li key={i}>
                  <div><Pill tone={KIND_TONE[e.kind] ?? 'neutral'}>{e.kind}</Pill> <span className="muted">{dhakaTime(e.at)}</span></div>
                  {Object.keys(e.detail ?? {}).length > 0 && <pre>{JSON.stringify(e.detail, null, 2)}</pre>}
                </li>
              ))}
            </ul>
          )}
        </Card>
      )}
    </main>
  );
}
