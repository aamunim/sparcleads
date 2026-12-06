import { PLAN_METERS } from '@/lib/console';
import { serverSupabase } from '@/lib/supabase/server';
import { savePack, savePlan, savePlanCredits } from './actions';

type Limit = { max: number | null; mode: string };
type Plan = {
  id: string; key: string; name_en: string; name_bn: string; public: boolean; version: number;
  price_monthly_bdt: number | null; price_yearly_bdt: number | null; limits: Record<string, Limit>; modules: string[]; subscribers: number;
  included_credits?: { sms?: number; ai?: number };
};

type Pack = { id: string; key: string; kind: string; credits: number; price_bdt: number; name_en: string; name_bn: string; active: boolean; sort: number; sold: number };

// Plans (§8.2 item 4, §8.5.2): every save is a new version; institutions stay on the version they bought until moved.
export default async function Plans({ searchParams }: { searchParams: Promise<{ edit?: string; msg?: string }> }) {
  const { edit, msg } = await searchParams;
  const supabase = await serverSupabase();
  const { data, error } = await supabase!.rpc('platform_plans');
  if (error) return <main><p role="alert" className="error">{error.message}</p></main>;
  const plans = (data ?? []) as unknown as Plan[];
  const { data: pk } = await supabase!.rpc('platform_credit_packs');
  const packs = (pk ?? []) as unknown as Pack[];
  const e = plans.find((p) => p.key === edit);
  return (
    <main className="wide">
      <h1>Plans</h1>
      {msg && <p role="status">{msg}</p>}
      <table>
        <thead><tr><th>Plan</th><th>Price (৳)</th><th>Limits</th><th>Modules</th><th>On it</th><th></th></tr></thead>
        <tbody>
          {plans.map((p) => (
            <tr key={p.id}>
              <td><strong>{p.name_en}</strong> v{p.version}<div className="muted">{p.key}{p.public ? '' : ' · hidden'}</div></td>
              <td>{p.price_monthly_bdt ?? '—'} / month<div className="muted">{p.price_yearly_bdt ?? '—'} / year</div></td>
              <td className="muted">
                {PLAN_METERS.map((m) => `${m}: ${p.limits?.[m]?.max ?? '∞'}${p.limits?.[m]?.mode === 'hard' ? ' hard' : ''}`).join(', ')}
              </td>
              <td className="muted">{(p.modules ?? []).join(', ') || 'all'}</td>
              <td>{p.subscribers}</td>
              <td><a href={`/console/plans?edit=${p.key}`}>Edit</a></td>
            </tr>
          ))}
        </tbody>
      </table>
      <h2>Included credits each month</h2>
      <p className="muted">Spent only on the platform&apos;s own SMS or AI. Unused included credits end with the month.</p>
      {plans.map((p) => (
        <form key={p.key} action={savePlanCredits} className="row">
          <input type="hidden" name="key" value={p.key} />
          <strong>{p.name_en}</strong>
          <label>SMS<input name="sms" type="number" min={0} defaultValue={p.included_credits?.sms ?? 0} /></label>
          <label>AI<input name="ai" type="number" min={0} defaultValue={p.included_credits?.ai ?? 0} /></label>
          <button type="submit">Save</button>
        </form>
      ))}
      <h2>Credit packs</h2>
      <table>
        <thead><tr><th>Pack</th><th>Credits</th><th>Price (৳)</th><th>Sold</th><th>State</th></tr></thead>
        <tbody>
          {packs.map((p) => (
            <tr key={p.id}>
              <td>{p.name_en}<div className="muted">{p.key} · {p.name_bn}</div></td>
              <td>{p.credits} {p.kind.toUpperCase()}</td><td>{p.price_bdt}</td><td>{p.sold}</td><td>{p.active ? 'on sale' : 'off'}</td>
            </tr>
          ))}
        </tbody>
      </table>
      <form action={savePack} className="stack">
        <p className="muted">New pack, or change one (same key).</p>
        <label>Key<input name="key" required pattern="[a-z][a-z0-9_]{1,30}" placeholder="sms_1000" /></label>
        <label>Kind<select name="kind"><option value="sms">SMS</option><option value="ai">AI</option></select></label>
        <label>Credits<input name="credits" type="number" min={1} required /></label>
        <label>Price (৳)<input name="price_bdt" type="number" min={1} required /></label>
        <label>Name (English)<input name="name_en" required maxLength={60} /></label>
        <label>Name (Bangla)<input name="name_bn" required maxLength={60} /></label>
        <label>Order<input name="sort" type="number" defaultValue={0} /></label>
        <label><input type="checkbox" name="active" defaultChecked /> On sale</label>
        <button type="submit">Save pack</button>
      </form>
      <h2>{e ? `Edit ${e.name_en} (saves version ${e.version + 1})` : 'New plan'}</h2>
      <form action={savePlan} className="stack" key={e?.key ?? 'new'}>
        <label>Key<input name="key" required pattern="[a-z][a-z0-9_]{1,30}" defaultValue={e?.key} readOnly={!!e} /></label>
        <label>Name (English)<input name="name_en" required defaultValue={e?.name_en} /></label>
        <label>Name (Bangla)<input name="name_bn" required defaultValue={e?.name_bn} /></label>
        <label><input type="checkbox" name="public" defaultChecked={e?.public ?? true} /> Shown on the pricing page</label>
        <label>Price per month (৳)<input name="price_monthly" type="number" min={0} defaultValue={e?.price_monthly_bdt ?? ''} /></label>
        <label>Price per year (৳)<input name="price_yearly" type="number" min={0} defaultValue={e?.price_yearly_bdt ?? ''} /></label>
        <fieldset>
          <legend>Limits (empty = no limit; hard stops new ones, soft only warns)</legend>
          {PLAN_METERS.map((m) => (
            <div className="row" key={m}>
              <label>{m}<input name={`max_${m}`} type="number" min={0} defaultValue={e?.limits?.[m]?.max ?? ''} /></label>
              <select name={`mode_${m}`} defaultValue={e?.limits?.[m]?.mode ?? 'soft'}>
                <option value="soft">soft</option>
                <option value="hard">hard</option>
              </select>
            </div>
          ))}
        </fieldset>
        <label>Modules (comma list, empty = all)<input name="modules" defaultValue={(e?.modules ?? []).join(', ')} /></label>
        <button type="submit">Save plan</button>
      </form>
    </main>
  );
}
