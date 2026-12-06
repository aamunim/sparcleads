import { dhakaTime } from '@/lib/console';
import { serverSupabase } from '@/lib/supabase/server';
import { confirmPayment, discountInvoice, refundPayment, saveCoupon, writeOffInvoice } from './actions';

type Payment = { id: string; method: string; amount: number; status: string; reference: string | null; duplicate: boolean; refunded: number };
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

// Billing (§8.5, D215): every invoice, confirming bank transfers, and coupons. Gateways settle on their own (service role).
export default async function Billing({ searchParams }: { searchParams: Promise<{ status?: string; msg?: string }> }) {
  const { status, msg } = await searchParams;
  const supabase = await serverSupabase();
  const [inv, cps] = await Promise.all([
    supabase!.rpc('platform_invoices', { p_status: status || undefined }),
    supabase!.rpc('platform_coupons'),
  ]);
  if (inv.error) return <main><p role="alert" className="error">{inv.error.message}</p></main>;
  const invoices = (inv.data ?? []) as unknown as Invoice[];
  const paths = invoices.flatMap((i) => i.slips.map((s) => s.path));
  if (paths.length) {
    const { data: signed } = await supabase!.storage.from('billing-slips').createSignedUrls(paths, 600);
    const byPath = new Map((signed ?? []).map((s) => [s.path, s.signedUrl]));
    invoices.forEach((i) => i.slips.forEach((s) => { s.url = byPath.get(s.path) ?? undefined; }));
  }
  const coupons = (cps.data ?? []) as unknown as Coupon[];
  return (
    <main className="wide">
      <h1>Billing</h1>
      {msg && <p role="status">{msg}</p>}
      <p>
        {['', 'open', 'paid', 'void'].map((s) => (
          <a key={s} href={s ? `/console/billing?status=${s}` : '/console/billing'} style={{ marginRight: 12 }}>
            {status === s || (!status && !s) ? <strong>{s || 'all'}</strong> : s || 'all'}
          </a>
        ))}
      </p>
      <table>
        <thead><tr><th>Invoice</th><th>Institution</th><th>Plan</th><th>Total (৳)</th><th>State</th><th>Payments</th><th></th></tr></thead>
        <tbody>
          {invoices.map((i) => (
            <tr key={i.id}>
              <td><a href={i.page_path} target="_blank" rel="noreferrer">{i.number}</a><div className="muted">{i.kind} · {dhakaTime(i.created_at)}</div>
                {i.credits.map((c) => <div key={c.number} className="muted">{c.number} {c.kind.replace('_', ' ')} ৳{c.amount}</div>)}</td>
              <td><a href={`/console/institutions/${i.institution_id}`}>{i.institution}</a></td>
              <td>{i.plan ?? '—'}<div className="muted">{i.period}</div></td>
              <td>{i.total}</td>
              <td>{i.status}{i.status === 'paid' && <div className="muted">{dhakaTime(i.paid_at)}</div>}
                {i.status === 'open' && i.due_at && <div className="muted">due {dhakaTime(i.due_at)}</div>}</td>
              <td className="muted">
                {i.payments.map((p) => (
                  <div key={p.id}>{p.method} {p.amount} {p.status}{p.duplicate ? ' · duplicate (refund or credit)' : ''}{p.reference ? ` · ${p.reference}` : ''}
                    {p.refunded > 0 && ` · refunded ${p.refunded}`}
                    {(p.status === 'succeeded' || (p.status === 'refunded' && p.refunded < p.amount)) && (
                      <details><summary>Refund</summary>
                        <form action={refundPayment} className="row">
                          <input type="hidden" name="payment" value={p.id} />
                          <input name="amount" type="number" min={1} max={p.amount - p.refunded} defaultValue={p.amount - p.refunded} required />
                          <input name="reference" placeholder="Refund reference" />
                          <input name="reason" required minLength={3} placeholder="Reason" />
                          <button type="submit">Record refund</button>
                        </form>
                      </details>
                    )}
                  </div>
                ))}
                {i.slips.map((s, n) => (
                  <div key={n}>Slip: {s.url ? <a href={s.url} target="_blank" rel="noreferrer">open</a> : s.path} · {dhakaTime(s.at)}{s.note ? ` · ${s.note}` : ''}</div>
                ))}
              </td>
              <td>
                {i.status === 'open' && (
                  <form action={confirmPayment} className="row">
                    <input type="hidden" name="invoice" value={i.id} />
                    <input name="reference" required minLength={3} placeholder="Bank reference" />
                    <input name="reason" required minLength={3} placeholder="Reason" />
                    <button type="submit">Mark paid</button>
                  </form>
                )}
                {i.status === 'open' && (
                  <details><summary>Discount or write off</summary>
                    <form action={discountInvoice} className="row">
                      <input type="hidden" name="invoice" value={i.id} />
                      <input name="amount" type="number" min={1} placeholder="৳ off" required />
                      <input name="reason" required minLength={3} placeholder="Reason" />
                      <button type="submit">Add discount</button>
                    </form>
                    <form action={writeOffInvoice} className="row">
                      <input type="hidden" name="invoice" value={i.id} />
                      <input name="reason" required minLength={3} placeholder="Reason" />
                      <button type="submit">Write off</button>
                    </form>
                  </details>
                )}
              </td>
            </tr>
          ))}
        </tbody>
      </table>
      {invoices.length === 0 && <p className="muted">No invoices.</p>}

      <h2>Coupons</h2>
      <table>
        <thead><tr><th>Code</th><th>Off</th><th>Plans</th><th>Until</th><th>Used</th><th>State</th></tr></thead>
        <tbody>
          {coupons.map((c) => (
            <tr key={c.id}>
              <td><strong>{c.code}</strong>{c.new_only && <div className="muted">new institutions only</div>}</td>
              <td>{c.kind === 'percent' ? `${c.value} %` : `৳${c.value}`}{c.months ? ` × ${c.months}` : ' always'}</td>
              <td className="muted">{(c.plans ?? []).join(', ') || 'all'}</td>
              <td className="muted">{c.valid_to ? dhakaTime(c.valid_to) : '—'}</td>
              <td>{c.used} use(s), {c.institutions}{c.max_total ? ` / ${c.max_total}` : ''} institution(s){c.max_per_institution ? ` · ≤${c.max_per_institution} each` : ''}</td>
              <td>{c.active ? 'active' : 'off'}</td>
            </tr>
          ))}
        </tbody>
      </table>
      <h3>New coupon, or change one (same code: only active, until and uses change)</h3>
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
        <label><input type="checkbox" name="new_only" /> New institutions only</label>
        <label><input type="checkbox" name="active" defaultChecked /> Active</label>
        <button type="submit">Save coupon</button>
      </form>
    </main>
  );
}
