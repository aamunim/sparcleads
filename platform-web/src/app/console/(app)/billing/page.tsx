import { dhakaTime } from '@/lib/console';
import { serverSupabase } from '@/lib/supabase/server';
import { confirmPayment, saveCoupon } from './actions';

type Payment = { method: string; amount: number; status: string; reference: string | null; duplicate: boolean };
type Invoice = {
  id: string; number: string; kind: string; period: string; total: number; status: string; plan: string | null;
  due_at: string | null; paid_at: string | null; created_at: string; institution_id: string; institution: string; payments: Payment[];
};
type Coupon = {
  id: string; code: string; kind: string; value: number; months: number | null; plans: string[] | null; valid_to: string | null;
  max_total: number | null; new_only: boolean; active: boolean; used: number;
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
              <td>{i.number}<div className="muted">{i.kind} · {dhakaTime(i.created_at)}</div></td>
              <td><a href={`/console/institutions/${i.institution_id}`}>{i.institution}</a></td>
              <td>{i.plan ?? '—'}<div className="muted">{i.period}</div></td>
              <td>{i.total}</td>
              <td>{i.status}{i.status === 'paid' && <div className="muted">{dhakaTime(i.paid_at)}</div>}
                {i.status === 'open' && i.due_at && <div className="muted">due {dhakaTime(i.due_at)}</div>}</td>
              <td className="muted">
                {i.payments.map((p, n) => (
                  <div key={n}>{p.method} {p.amount} {p.status}{p.duplicate ? ' · duplicate (refund or credit)' : ''}{p.reference ? ` · ${p.reference}` : ''}</div>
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
              <td>{c.used}{c.max_total ? ` / ${c.max_total}` : ''}</td>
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
        <label>Most uses<input name="max_total" type="number" min={1} /></label>
        <label><input type="checkbox" name="new_only" /> New institutions only</label>
        <label><input type="checkbox" name="active" defaultChecked /> Active</label>
        <button type="submit">Save coupon</button>
      </form>
    </main>
  );
}
