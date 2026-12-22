import { dhakaTime } from '@/lib/console';
import { serverSupabase } from '@/lib/supabase/server';
import { invoiceTone, taka } from '@/lib/consoleUi';
import { Drawer } from '@/components/console/Drawer';
import { Card, Empty, ErrorNote, PageHeader, Pill, Tabs } from '@/components/console/ui';
import { confirmPayment, discountInvoice, refundPayment, refundThroughGateway, resolveGatewayRefund, saveCoupon, writeOffInvoice } from './actions';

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
        title="Billing & invoices"
        subtitle={`${invoices.length} invoice(s)${openTotal ? ` · ${taka(openTotal)} open` : ''}${withSlip ? ` · ${withSlip} with a deposit slip to check` : ''}`}
        actions={
          <>
          <a className="btn secondary" href="/console/billing/events">Gateway log</a>
          <Drawer label="New coupon" title="New coupon, or change one">
            <p className="muted">Same code: only active, until and uses change.</p>
                  <form action={saveCoupon} className="stack">
                    <label>Code<input name="code" required pattern="[A-Za-z0-9]{4,20}" /></label>
                    <label>Kind
                      <select name="kind" defaultValue="percent">
                        <option value="percent">percent off</option>
                        <option value="fixed">taka off</option>
                      </select>
                    </label>
                    <label>Value<input name="value" type="number" min={1} required /></label>
                    <label>Payments it applies to (empty = every payment)<input name="months" type="number" min={1} /></label>
                    <label>Plans (comma list of keys, empty = all)<input name="plans" /></label>
                    <label>Valid until<input name="valid_to" type="date" /></label>
                    <label>Most institutions<input name="max_total" type="number" min={1} /></label>
                    <label>Most uses per institution<input name="max_per_institution" type="number" min={1} /></label>
                    <label className="check"><input type="checkbox" name="new_only" /> New institutions only</label>
                    <label className="check"><input type="checkbox" name="active" defaultChecked /> Active</label>
                    <button type="submit">Save coupon</button>
                  </form>
          </Drawer>
          </>
        }
      />
      <Tabs label="Invoice state" active={status || 'all'}
        items={[['all', 'All'], ['open', 'Open'], ['paid', 'Paid'], ['void', 'Void']].map(([k, l]) => ({ key: k, label: l, href: k === 'all' ? '/console/billing' : `/console/billing?status=${k}` }))} />
      {invoices.length === 0 ? <div className="card"><Empty title="No invoices here" /></div> : (
        <div className="table-wrap">
          <table>
            <thead><tr><th>Invoice</th><th>Institution</th><th>Plan</th><th className="num">Total</th><th>State</th><th>Payments</th><th></th></tr></thead>
            <tbody>
              {invoices.map((i) => (
                <tr key={i.id} id={`inv-${i.id}`}>
                  <td><a href={i.page_path} target="_blank" rel="noreferrer"><strong>{i.number}</strong></a><div className="muted">{i.kind} · {dhakaTime(i.created_at)}</div>
                    {i.credits.map((c) => <div key={c.number} className="muted">{c.number} {c.kind.replace('_', ' ')} {taka(c.amount)}</div>)}</td>
                  <td><a href={`/console/institutions/${i.institution_id}?tab=billing`}>{i.institution}</a></td>
                  <td>{i.plan ?? '—'}<div className="muted">{i.period}</div></td>
                  <td className="num"><strong>{taka(i.total)}</strong></td>
                  <td><Pill tone={invoiceTone(i.status, i.due_at, now)}>{i.status === 'open' && i.due_at && new Date(i.due_at) < now ? 'overdue' : i.status}</Pill>
                    {i.status === 'paid' && <div className="muted">{dhakaTime(i.paid_at)}</div>}
                    {i.status === 'open' && i.due_at && <div className="muted">due {dhakaTime(i.due_at)}</div>}</td>
                  <td>
                    {i.payments.map((p) => (
                      <div key={p.id} style={{ display: 'flex', flexWrap: 'wrap', gap: 6, alignItems: 'center', marginBottom: 4 }}>
                        <Pill tone={p.status === 'succeeded' ? 'ok' : p.status === 'pending' ? 'warn' : p.status === 'failed' ? 'danger' : 'neutral'}>{p.method} {p.status}</Pill>
                        <span>{taka(p.amount)}</span>
                        {p.duplicate && <Pill tone="warn">duplicate</Pill>}
                        {p.reference && (p.reference.startsWith('bank:')
                          ? <span className="muted">{p.reference}</span>
                          : <a className="muted" href={`/console/billing/events?ref=${encodeURIComponent(p.reference)}`}>{p.reference}</a>)}
                        {p.refunded > 0 && <span className="muted">refunded {taka(p.refunded)}</span>}
                        {p.gateway_refund && p.gateway_refund.status !== 'done' && (
                          <Pill tone={p.gateway_refund.status === 'failed' || p.gateway_refund.status === 'unknown' ? 'danger' : 'warn'}>
                            {`refund ${taka(p.gateway_refund.amount)} ${p.gateway_refund.status === 'unknown' ? 'needs a check' : p.gateway_refund.status}`}
                          </Pill>
                        )}
                        {p.gateway_refund?.status === 'failed' && p.gateway_refund.note && <span className="muted">{p.gateway_refund.note}</span>}
                        {p.gateway_refund?.status === 'unknown' && (
                          <Drawer label="Check refund" variant="ghost" title={`Refund ${i.number}: what happened?`}>
                            <form action={resolveGatewayRefund} className="stack">
                              <input type="hidden" name="refund" value={p.gateway_refund.id} />
                              <p className="muted">{p.gateway_refund.note} Look in the {p.method} merchant panel first: sending it again could pay it back twice.</p>
                              <label className="check"><input type="radio" name="went" value="yes" required /> The money went back</label>
                              <label className="check"><input type="radio" name="went" value="no" /> It did not</label>
                              <label>Refund reference<input name="reference" /></label>
                              <label>What you saw<input name="reason" required minLength={3} /></label>
                              <button type="submit">Save</button>
                            </form>
                          </Drawer>
                        )}
                        {p.can_gateway && p.status === 'succeeded' && !['queued', 'working', 'unknown'].includes(p.gateway_refund?.status ?? '') && (
                          <Drawer label="Refund through gateway" variant="ghost" title={`Refund ${i.number} through ${p.method}`}>
                            <form action={refundThroughGateway} className="stack">
                              <input type="hidden" name="payment" value={p.id} />
                              <label>Amount (৳)<input name="amount" type="number" min={1} step="0.01" max={p.amount - p.refunded} defaultValue={p.amount - p.refunded} required /></label>
                              <label>Reason<input name="reason" required minLength={3} /></label>
                              <button type="submit" className="danger">Send the money back</button>
                            </form>
                          </Drawer>
                        )}
                        {(p.status === 'succeeded' || (p.status === 'refunded' && p.refunded < p.amount)) && (
                          <Drawer label="Record refund" variant="ghost" title={`Refund ${i.number}`}>
                            <form action={refundPayment} className="stack">
                              <input type="hidden" name="payment" value={p.id} />
                              <label>Amount (৳)<input name="amount" type="number" min={1} max={p.amount - p.refunded} defaultValue={p.amount - p.refunded} required /></label>
                              <label>Refund reference<input name="reference" /></label>
                              <label>Reason<input name="reason" required minLength={3} /></label>
                              <button type="submit" className="danger">Record refund</button>
                            </form>
                          </Drawer>
                        )}
                      </div>
                    ))}
                    {i.slips.map((s, n) => (
                      <div key={n} className="muted">Slip: {s.url ? <a href={s.url} target="_blank" rel="noreferrer">open</a> : s.path} · {dhakaTime(s.at)}{s.note ? ` · ${s.note}` : ''}</div>
                    ))}
                    {i.payments.length === 0 && i.slips.length === 0 && <span className="muted">—</span>}
                  </td>
                  <td>
                    {i.status === 'open' && (
                      <div className="actions" style={{ flexWrap: 'nowrap' }}>
                        <Drawer label="Mark paid" variant="primary" title={`Mark ${i.number} paid`}>
                          <form action={confirmPayment} className="stack">
                            <input type="hidden" name="invoice" value={i.id} />
                            <p className="muted">{i.institution} · {taka(i.total)}</p>
                            <label>Bank reference<input name="reference" required minLength={3} /></label>
                            <label>Reason<input name="reason" required minLength={3} /></label>
                            <button type="submit">Mark paid</button>
                          </form>
                        </Drawer>
                        <Drawer label="Adjust" title={`Discount or write off ${i.number}`}>
                          <form action={discountInvoice} className="stack">
                            <input type="hidden" name="invoice" value={i.id} />
                            <label>Discount (৳)<input name="amount" type="number" min={1} required /></label>
                            <label>Reason<input name="reason" required minLength={3} /></label>
                            <button type="submit">Add discount</button>
                          </form>
                          <hr style={{ border: 0, borderTop: '1px solid var(--c-line)', width: '100%' }} />
                          <form action={writeOffInvoice} className="stack">
                            <input type="hidden" name="invoice" value={i.id} />
                            <label>Reason to write off<input name="reason" required minLength={3} /></label>
                            <button type="submit" className="danger">Write off</button>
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

      <Card title="Coupons" flush>
        <div className="table-wrap">
          <table>
            <thead><tr><th>Code</th><th>Off</th><th>Plans</th><th>Until</th><th>Used</th><th>State</th></tr></thead>
            <tbody>
              {coupons.map((c) => (
                <tr key={c.id}>
                  <td><strong>{c.code}</strong>{c.new_only && <div className="muted">new institutions only</div>}</td>
                  <td>{c.kind === 'percent' ? `${c.value} %` : taka(c.value)}{c.months ? ` × ${c.months}` : ' always'}</td>
                  <td className="muted">{(c.plans ?? []).join(', ') || 'all'}</td>
                  <td className="muted">{c.valid_to ? dhakaTime(c.valid_to) : '—'}</td>
                  <td>{c.used} use(s), {c.institutions}{c.max_total ? ` / ${c.max_total}` : ''} institution(s){c.max_per_institution ? ` · ≤${c.max_per_institution} each` : ''}</td>
                  <td><Pill tone={c.active ? 'ok' : 'neutral'}>{c.active ? 'active' : 'off'}</Pill></td>
                </tr>
              ))}
              {coupons.length === 0 && <tr><td colSpan={6} className="muted">No coupons yet</td></tr>}
            </tbody>
          </table>
        </div>
      </Card>
    </main>
  );
}
