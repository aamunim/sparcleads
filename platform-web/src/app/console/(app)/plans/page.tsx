import { Fragment } from 'react';
import { PLAN_METERS } from '@/lib/console';
import { serverSupabase } from '@/lib/supabase/server';
import { taka } from '@/lib/consoleUi';
import { Drawer } from '@/components/console/Drawer';
import { Card, ErrorNote, PageHeader, Pill } from '@/components/console/ui';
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
  const { edit } = await searchParams;
  const supabase = await serverSupabase();
  const { data, error } = await supabase!.rpc('platform_plans');
  if (error) return <ErrorNote message={error.message} />;
  const plans = (data ?? []) as unknown as Plan[];
  const { data: pk } = await supabase!.rpc('platform_credit_packs');
  const packs = (pk ?? []) as unknown as Pack[];
  const e = plans.find((p) => p.key === edit);
  return (
    <main>
      <PageHeader
        title="Plans & credits"
        subtitle="Every save is a new version; institutions stay on the version they bought until moved."
        actions={
          <>
            <Drawer label="New credit pack" title="New credit pack, or change one (same key)">
              <form action={savePack} className="stack">
                <label>Key<input name="key" required pattern="[a-z][a-z0-9_]{1,30}" placeholder="sms_1000" /></label>
                <label>Kind<select name="kind"><option value="sms">SMS</option><option value="ai">AI</option></select></label>
                <label>Credits<input name="credits" type="number" min={1} required /></label>
                <label>Price (৳)<input name="price_bdt" type="number" min={1} required /></label>
                <label>Name (English)<input name="name_en" required maxLength={60} /></label>
                <label>Name (Bangla)<input name="name_bn" required maxLength={60} /></label>
                <label>Order<input name="sort" type="number" defaultValue={0} /></label>
                <label className="check"><input type="checkbox" name="active" defaultChecked /> On sale</label>
                <button type="submit">Save pack</button>
              </form>
            </Drawer>
            <Drawer label={e ? `Edit ${e.name_en}` : 'New plan'} variant="primary" open={!!e}
              title={e ? `Edit ${e.name_en} (saves version ${e.version + 1})` : 'New plan'}>
              <form action={savePlan} className="stack" key={e?.key ?? 'new'}>
                <label>Key<input name="key" required pattern="[a-z][a-z0-9_]{1,30}" defaultValue={e?.key} readOnly={!!e} /></label>
                <label>Name (English)<input name="name_en" required defaultValue={e?.name_en} /></label>
                <label>Name (Bangla)<input name="name_bn" required defaultValue={e?.name_bn} /></label>
                <label className="check"><input type="checkbox" name="public" defaultChecked={e?.public ?? true} /> Shown on the pricing page</label>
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
            </Drawer>
          </>
        }
      />
      <div className="kpis">
        {plans.map((p) => (
          <div className="card" key={p.id}>
            <div className="card-head">
              <h2>{p.name_en}</h2>
              <Pill tone="teal">v{p.version}</Pill>
              {!p.public && <Pill>hidden</Pill>}
              <div className="actions"><a className="btn secondary small" href={`/console/plans?edit=${p.key}`}>Edit</a></div>
            </div>
            <div>
              <span style={{ fontSize: 24, fontWeight: 700 }}>{p.price_monthly_bdt != null ? taka(p.price_monthly_bdt) : '—'}</span>
              <span className="muted"> / month · {p.price_yearly_bdt != null ? taka(p.price_yearly_bdt) : '—'} / year</span>
            </div>
            <dl className="kv">
              {PLAN_METERS.map((m) => (
                <Fragment key={m}><dt>{m.replace('_', ' ')}</dt><dd>{p.limits?.[m]?.max ?? '∞'}{p.limits?.[m]?.mode === 'hard' ? ' (hard)' : ''}</dd></Fragment>
              ))}
              <dt>Modules</dt><dd>{(p.modules ?? []).join(', ') || 'all'}</dd>
              <dt>On it</dt><dd><a href={`/console?plan=${p.key}`}>{p.subscribers} institution(s)</a></dd>
            </dl>
            <form action={savePlanCredits} className="row">
              <input type="hidden" name="key" value={p.key} />
              <label>SMS / month<input name="sms" type="number" min={0} defaultValue={p.included_credits?.sms ?? 0} style={{ width: 100 }} /></label>
              <label>AI / month<input name="ai" type="number" min={0} defaultValue={p.included_credits?.ai ?? 0} style={{ width: 100 }} /></label>
              <button type="submit" className="secondary">Save credits</button>
            </form>
          </div>
        ))}
      </div>
      <p className="muted">Included credits are spent only on the platform&apos;s own SMS or AI. Unused included credits end with the month.</p>
      <Card title="Credit packs" flush>
        <div className="table-wrap">
          <table>
            <thead><tr><th>Pack</th><th className="num">Credits</th><th className="num">Price</th><th className="num">Sold</th><th>State</th></tr></thead>
            <tbody>
              {packs.map((p) => (
                <tr key={p.id}>
                  <td>{p.name_en}<div className="muted">{p.key} · {p.name_bn}</div></td>
                  <td className="num">{p.credits} {p.kind.toUpperCase()}</td><td className="num">{taka(p.price_bdt)}</td><td className="num">{p.sold}</td>
                  <td><Pill tone={p.active ? 'ok' : 'neutral'}>{p.active ? 'on sale' : 'off'}</Pill></td>
                </tr>
              ))}
              {packs.length === 0 && <tr><td colSpan={5} className="muted">No packs yet</td></tr>}
            </tbody>
          </table>
        </div>
      </Card>
    </main>
  );
}
