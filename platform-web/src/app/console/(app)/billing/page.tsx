import { dhakaTime } from '@/lib/console';
import { serverSupabase } from '@/lib/supabase/server';
import { invoiceTone, taka } from '@/lib/consoleUi';
import { Drawer } from '@/components/console/Drawer';
import { Card, Empty, ErrorNote, PageHeader, Pill, Tabs } from '@/components/console/ui';
import { confirmPayment, discountInvoice, refundPayment, refundThroughGateway, resolveGatewayRefund, saveCoupon, writeOffInvoice } from './actions';
import { getT } from '@/lib/consoleLang';

type Payment = { id: string; method: string; amount: number; status: string; reference: string | null; duplicate: boolean; refunded: number;
  can_gateway: boolean | null; gateway_refund: { id: string; amount: number; status: string; note: string | null } | null };
type Slip = { path: string; at: string; note: string | null; url?: string };
type Invoice = {
  id: string; number: string; kind: string; period: string; total: number; status: string; plan: string | null;
  due_at: string | null; paid_at: string | null; created_at: string; institution_id: string; institution: string; payments: Payment[];
  page_path: string; slips: Slip[]; credits: { number: string; kind: string; amount: number }[];
};
type Coupon = {
  id: string; code: string; kind: string; value: number; months: number | null; plans: string[] | null; valid_to: string | null;
  max_total: number | null; max_per_institution: number | null; new_only: boolean; active: boolean; used: number; institutions: number;
};

// Billing (§8.5, D215, D222): every invoice, confirming bank transfers, adjustments and coupons. Gateways settle on their own.
export default async function Billing({ searchParams }: { searchParams: Promise<{ status?: string }> }) {
  const t = await getT();
  const { status } = await searchParams;
  const supabase = await serverSupabase();
  const [inv, cps] = await Promise.all([
    supabase!.rpc('platform_invoices', { p_status: status || undefined }),
    supabase!.rpc('platform_coupons'),
  ]);
  if (inv.error) return <ErrorNote message={inv.error.message} retry="/console/billing" />;
  const invoices = (inv.data ?? []) as unknown as Invoice[];
  const paths = invoices.flatMap((i) => i.slips.map((s) => s.path));
  if (paths.length) {
    const { data: signed } = await supabase!.storage.from('billing-slips').createSignedUrls(paths, 600);
    const byPath = new Map((signed ?? []).map((s) => [s.path, s.signedUrl]));
    invoices.forEach((i) => i.slips.forEach((s) => { s.url = byPath.get(s.path) ?? undefined; }));
  }
  const coupons = (cps.data ?? []) as unknown as Coupon[];
  const now = new Date();
  const openTotal = invoices.filter((i) => i.status === 'open').reduce((a, i) => a + Number(i.total), 0);
  const withSlip = invoices.filter((i) => i.status === 'open' && i.slips.length > 0).length;
  return (
    <main>
      <PageHeader
        title={t('Billing & invoices')}
        subtitle={t('{0} invoice(s){1}{2}', invoices.length, openTotal ? t(' · {0} open', taka(openTotal)) : '', withSlip ? t(' · {0} with a deposit slip to check', withSlip) : '')}
        actions={
          <>
          <a className="btn secondary" href="/console/billing/events">{t('Gateway log')}</a>
          <Drawer label={t('New coupon')} title={t('New coupon, or change one')}>
            <p className="muted">{t('Same code: only active, until and uses change.')}</p>
                  <form action={saveCoupon} className="stack">
                    <label>{t('Code')}<input name="code" required pattern="[A-Za-z0-9]{4,20}" /></label>
                    <label>{t('Kind')}
                      <select name="kind" defaultValue="percent">
                        <option value="percent">{t('percent off')}</option>
                        <option value="fixed">{t('taka off')}</option>
                      </select>
                    </label>
                    <label>{t('Value')}<input name="value" type="number" min={1} required /></label>
                    <label>{t('Payments it applies to (empty = every payment)')}<input name="months" type="number" min={1} /></label>
                    <label>{t('Plans (comma list of keys, empty = all)')}<input name="plans" /></label>
                    <label>{t('Valid until')}<input name="valid_to" type="date" /></label>
                    <label>{t('Most institutions')}<input name="max_total" type="number" min={1} /></label>
                    <label>{t('Most uses per institution')}<input name="max_per_institution" type="number" min={1} /></label>
                    <label className="check"><input type="checkbox" name="new_only" /> {t('New institutions only')}</label>
                    <label className="check"><input type="checkbox" name="active" defaultChecked /> {t('Active')}</label>
                    <button type="submit">{t('Save coupon')}</button>
                  </form>
          </Drawer>
          </>
        }
      />
      <Tabs label={t('Invoice state')} active={status || t('all')}
        items={[['all', t('All')], ['open', t('Open')], ['paid', t('Paid')], ['void', t('Void')]].map(([k, l]) => ({ key: k, label: l, href: k === 'all' ? '/console/billing' : `/console/billing?status=${k}` }))} />
      {invoices.length === 0 ? <div className="card"><Empty title={t('No invoices here')} /></div> : (
        <div className="table-wrap">
          <table>
            <thead><tr><th>{t('Invoice')}</th><th>{t('Institution')}</th><th>{t('Plan')}</th><th className="num">{t('Total')}</th><th>{t('State')}</th><th>{t('Payments')}</th><th></th></tr></thead>
            <tbody>
              {invoices.map((i) => (
                <tr key={i.id} id={`inv-${i.id}`}>
                  <td><a href={i.page_path} target="_blank" rel="noreferrer"><strong>{i.number}</strong></a><div className="muted">{t(i.kind)} · {dhakaTime(i.created_at)}</div>
                    {i.credits.map((c) => <div key={c.number} className="muted">{c.number} {t(c.kind)} {taka(c.amount)}</div>)}</td>
                  <td><a href={`/console/institutions/${i.institution_id}?tab=billing`}>{i.institution}</a></td>
                  <td>{i.plan ?? '—'}<div className="muted">{t(i.period ?? '')}</div></td>
                  <td className="num"><strong>{taka(i.total)}</strong></td>
                  <td><Pill tone={invoiceTone(i.status, i.due_at, now)}>{i.status === 'open' && i.due_at && new Date(i.due_at) < now ? t('overdue') : t(i.status)}</Pill>
                    {i.status === 'paid' && <div className="muted">{dhakaTime(i.paid_at)}</div>}
                    {i.status === 'open' && i.due_at && <div className="muted">{t('due')} {dhakaTime(i.due_at)}</div>}</td>
                  <td>
                    {i.payments.map((p) => (
                      <div key={p.id} style={{ display: 'flex', flexWrap: 'wrap', gap: 6, alignItems: 'center', marginBottom: 4 }}>
                        <Pill tone={p.status === 'succeeded' ? 'ok' : p.status === 'pending' ? 'warn' : p.status === 'failed' ? 'danger' : 'neutral'}>{p.method} {t(p.status)}</Pill>
                        <span>{taka(p.amount)}</span>
                        {p.duplicate && <Pill tone="warn">{t('duplicate')}</Pill>}
                        {p.reference && (p.reference.startsWith('bank:')
                          ? <span className="muted">{p.reference}</span>
                          : <a className="muted" href={`/console/billing/events?ref=${encodeURIComponent(p.reference)}`}>{p.reference}</a>)}
                        {p.refunded > 0 && <span className="muted">{t('refunded')} {taka(p.refunded)}</span>}
                        {p.gateway_refund && p.gateway_refund.status !== 'done' && (
                          <Pill tone={p.gateway_refund.status === 'failed' || p.gateway_refund.status === 'unknown' ? 'danger' : 'warn'}>
                            {t('refund {0} {1}', taka(p.gateway_refund.amount), p.gateway_refund.status === 'unknown' ? t('needs a check') : p.gateway_refund.status)}
                          </Pill>
                        )}
                        {p.gateway_refund?.status === 'failed' && p.gateway_refund.note && <span className="muted">{p.gateway_refund.note}</span>}
                        {p.gateway_refund?.status === 'unknown' && (
                          <Drawer label={t('Check refund')} variant="ghost" title={t('Refund {0}: what happened?', i.number)}>
                            <form action={resolveGatewayRefund} className="stack">
                              <input type="hidden" name="refund" value={p.gateway_refund.id} />
                              <p className="muted">{p.gateway_refund.note} {t('Look in the')} {p.method} {t('merchant panel first: sending it again could pay it back twice.')}</p>
                              <label className="check"><input type="radio" name="went" value="yes" required /> {t('The money went back')}</label>
                              <label className="check"><input type="radio" name="went" value="no" /> {t('It did not')}</label>
                              <label>{t('Refund reference')}<input name="reference" /></label>
                              <label>{t('What you saw')}<input name="reason" required minLength={3} /></label>
                              <button type="submit">{t('Save')}</button>
                            </form>
                          </Drawer>
                        )}
                        {p.can_gateway && p.status === 'succeeded' && !['queued', 'working', 'unknown'].includes(p.gateway_refund?.status ?? '') && (
                          <Drawer label={t('Refund through gateway')} variant="ghost" title={t('Refund {0} through {1}', i.number, p.method)}>
                            <form action={refundThroughGateway} className="stack">
                              <input type="hidden" name="payment" value={p.id} />
                              <label>{t('Amount (৳)')}<input name="amount" type="number" min={1} step="0.01" max={p.amount - p.refunded} defaultValue={p.amount - p.refunded} required /></label>
                              <label>{t('Reason')}<input name="reason" required minLength={3} /></label>
                              <button type="submit" className="danger">{t('Send the money back')}</button>
                            </form>
                          </Drawer>
                        )}
                        {(p.status === 'succeeded' || (p.status === 'refunded' && p.refunded < p.amount)) && (
                          <Drawer label={t('Record refund')} variant="ghost" title={t('Refund {0}', i.number)}>
                            <form action={refundPayment} className="stack">
                              <input type="hidden" name="payment" value={p.id} />
                              <label>{t('Amount (৳)')}<input name="amount" type="number" min={1} max={p.amount - p.refunded} defaultValue={p.amount - p.refunded} required /></label>
                              <label>{t('Refund reference')}<input name="reference" /></label>
                              <label>{t('Reason')}<input name="reason" required minLength={3} /></label>
                              <button type="submit" className="danger">{t('Record refund')}</button>
                            </form>
                          </Drawer>
                        )}
                      </div>
                    ))}
                    {i.slips.map((s, n) => (
                      <div key={n} className="muted">{t('Slip:')} {s.url ? <a href={s.url} target="_blank" rel="noreferrer">{t('open')}</a> : s.path} · {dhakaTime(s.at)}{s.note ? ` · ${s.note}` : ''}</div>
                    ))}
                    {i.payments.length === 0 && i.slips.length === 0 && <span className="muted">—</span>}
                  </td>
                  <td>
                    {i.status === 'open' && (
                      <div className="actions" style={{ flexWrap: 'nowrap' }}>
                        <Drawer label={t('Mark paid')} variant="primary" title={t('Mark {0} paid', i.number)}>
                          <form action={confirmPayment} className="stack">
                            <input type="hidden" name="invoice" value={i.id} />
                            <p className="muted">{i.institution} · {taka(i.total)}</p>
                            <label>{t('Bank reference')}<input name="reference" required minLength={3} /></label>
                            <label>{t('Reason')}<input name="reason" required minLength={3} /></label>
                            <button type="submit">{t('Mark paid')}</button>
                          </form>
                        </Drawer>
                        <Drawer label={t('Adjust')} title={t('Discount or write off {0}', i.number)}>
                          <form action={discountInvoice} className="stack">
                            <input type="hidden" name="invoice" value={i.id} />
                            <label>{t('Discount (৳)')}<input name="amount" type="number" min={1} required /></label>
                            <label>{t('Reason')}<input name="reason" required minLength={3} /></label>
                            <button type="submit">{t('Add discount')}</button>
                          </form>
                          <hr style={{ border: 0, borderTop: '1px solid var(--c-line)', width: '100%' }} />
                          <form action={writeOffInvoice} className="stack">
                            <input type="hidden" name="invoice" value={i.id} />
                            <label>{t('Reason to write off')}<input name="reason" required minLength={3} /></label>
                            <button type="submit" className="danger">{t('Write off')}</button>
                          </form>
                        </Drawer>
                      </div>
                    )}
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}

      <Card title={t('Coupons')} flush>
        <div className="table-wrap">
          <table>
            <thead><tr><th>{t('Code')}</th><th>{t('Off')}</th><th>{t('Plans')}</th><th>{t('Until')}</th><th>{t('Used')}</th><th>{t('State')}</th></tr></thead>
            <tbody>
              {coupons.map((c) => (
                <tr key={c.id}>
                  <td><strong>{c.code}</strong>{c.new_only && <div className="muted">{t('new institutions only')}</div>}</td>
                  <td>{c.kind === 'percent' ? `${c.value} %` : taka(c.value)}{c.months ? ` × ${c.months}` : t(' always')}</td>
                  <td className="muted">{(c.plans ?? []).join(', ') || t('all')}</td>
                  <td className="muted">{c.valid_to ? dhakaTime(c.valid_to) : '—'}</td>
                  <td>{c.used} {t('use(s),')} {c.institutions}{c.max_total ? ` / ${c.max_total}` : ''} {t('institution(s)')}{c.max_per_institution ? t(' · ≤{0} each', c.max_per_institution) : ''}</td>
                  <td><Pill tone={c.active ? 'ok' : 'neutral'}>{t(c.active ? 'active' : 'off')}</Pill></td>
                </tr>
              ))}
              {coupons.length === 0 && <tr><td colSpan={6} className="muted">{t('No coupons yet')}</td></tr>}
            </tbody>
          </table>
        </div>
      </Card>
    </main>
  );
}
