import { Fragment } from 'react';
import { PLAN_METERS } from '@/lib/console';
import { serverSupabase } from '@/lib/supabase/server';
import { taka } from '@/lib/consoleUi';
import { Drawer } from '@/components/console/Drawer';
import { Card, ErrorNote, PageHeader, Pill } from '@/components/console/ui';
import { savePack, savePlan, savePlanCredits } from './actions';
import { getT } from '@/lib/consoleLang';

type Limit = { max: number | null; mode: string };
type Plan = {
  id: string; key: string; name_en: string; name_bn: string; public: boolean; version: number;
  price_monthly_bdt: number | null; price_yearly_bdt: number | null; limits: Record<string, Limit>; modules: string[]; subscribers: number;
  included_credits?: { sms?: number; ai?: number };
};

type Pack = { id: string; key: string; kind: string; credits: number; price_bdt: number; name_en: string; name_bn: string; active: boolean; sort: number; sold: number };

// Plans (§8.2 item 4, §8.5.2): every save is a new version; institutions stay on the version they bought until moved.
export default async function Plans({ searchParams }: { searchParams: Promise<{ edit?: string; msg?: string }> }) {
  const t = await getT();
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
        title={t('Plans & credits')}
        subtitle={t('Every save is a new version; institutions stay on the version they bought until moved.')}
        actions={
          <>
            <Drawer label={t('New credit pack')} title={t('New credit pack, or change one (same key)')}>
              <form action={savePack} className="stack">
                <label>{t('Key')}<input name="key" required pattern="[a-z][a-z0-9_]{1,30}" placeholder={t('sms_1000')} /></label>
                <label>{t('Kind')}<select name="kind"><option value="sms">{t('SMS')}</option><option value="ai">{t('AI')}</option></select></label>
                <label>{t('Credits')}<input name="credits" type="number" min={1} required /></label>
                <label>{t('Price (৳)')}<input name="price_bdt" type="number" min={1} required /></label>
                <label>{t('Name (English)')}<input name="name_en" required maxLength={60} /></label>
                <label>{t('Name (Bangla)')}<input name="name_bn" required maxLength={60} /></label>
                <label>{t('Order')}<input name="sort" type="number" defaultValue={0} /></label>
                <label className="check"><input type="checkbox" name="active" defaultChecked /> {t('On sale')}</label>
                <button type="submit">{t('Save pack')}</button>
              </form>
            </Drawer>
            <Drawer label={e ? t('Edit {0}', e.name_en) : t('New plan')} variant="primary" open={!!e}
              title={e ? t('Edit {0} (saves version {1})', e.name_en, e.version + 1) : t('New plan')}>
              <form action={savePlan} className="stack" key={e?.key ?? 'new'}>
                <label>{t('Key')}<input name="key" required pattern="[a-z][a-z0-9_]{1,30}" defaultValue={e?.key} readOnly={!!e} /></label>
                <label>{t('Name (English)')}<input name="name_en" required defaultValue={e?.name_en} /></label>
                <label>{t('Name (Bangla)')}<input name="name_bn" required defaultValue={e?.name_bn} /></label>
                <label className="check"><input type="checkbox" name="public" defaultChecked={e?.public ?? true} /> {t('Shown on the pricing page')}</label>
                <label>{t('Price per month (৳)')}<input name="price_monthly" type="number" min={0} defaultValue={e?.price_monthly_bdt ?? ''} /></label>
                <label>{t('Price per year (৳)')}<input name="price_yearly" type="number" min={0} defaultValue={e?.price_yearly_bdt ?? ''} /></label>
                <fieldset>
                  <legend>{t('Limits (empty = no limit; hard stops new ones, soft only warns)')}</legend>
                  {PLAN_METERS.map((m) => (
                    <div className="row" key={m}>
                      <label>{t(m)}<input name={`max_${m}`} type="number" min={0} defaultValue={e?.limits?.[m]?.max ?? ''} /></label>
                      <select name={`mode_${m}`} defaultValue={e?.limits?.[m]?.mode ?? 'soft'}>
                        <option value="soft">{t('soft')}</option>
                        <option value="hard">{t('hard')}</option>
                      </select>
                    </div>
                  ))}
                </fieldset>
                <label>{t('Modules (comma list, empty = all)')}<input name="modules" defaultValue={(e?.modules ?? []).join(', ')} /></label>
                <button type="submit">{t('Save plan')}</button>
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
              {!p.public && <Pill>{t('hidden')}</Pill>}
              <div className="actions"><a className="btn secondary small" href={`/console/plans?edit=${p.key}`}>{t('Edit')}</a></div>
            </div>
            <div>
              <span style={{ fontSize: 24, fontWeight: 700 }}>{p.price_monthly_bdt != null ? taka(p.price_monthly_bdt) : '—'}</span>
              <span className="muted"> {t('/ month ·')} {p.price_yearly_bdt != null ? taka(p.price_yearly_bdt) : '—'} {t('/ year')}</span>
            </div>
            <dl className="kv">
              {PLAN_METERS.map((m) => (
                <Fragment key={m}><dt>{t(m)}</dt><dd>{p.limits?.[m]?.max ?? '∞'}{p.limits?.[m]?.mode === 'hard' ? t(' (hard)') : ''}</dd></Fragment>
              ))}
              <dt>{t('Modules')}</dt><dd>{(p.modules ?? []).join(', ') || t('all')}</dd>
              <dt>{t('On it')}</dt><dd><a href={`/console?plan=${p.key}`}>{p.subscribers} {t('institution(s)')}</a></dd>
            </dl>
            <form action={savePlanCredits} className="row">
              <input type="hidden" name="key" value={p.key} />
              <label>{t('SMS / month')}<input name="sms" type="number" min={0} defaultValue={p.included_credits?.sms ?? 0} style={{ width: 100 }} /></label>
              <label>{t('AI / month')}<input name="ai" type="number" min={0} defaultValue={p.included_credits?.ai ?? 0} style={{ width: 100 }} /></label>
              <button type="submit" className="secondary">{t('Save credits')}</button>
            </form>
          </div>
        ))}
      </div>
      <p className="muted">{t('Included credits are spent only on the platform\'s own SMS or AI. Unused included credits end with the month.')}</p>
      <Card title={t('Credit packs')} flush>
        <div className="table-wrap">
          <table>
            <thead><tr><th>{t('Pack')}</th><th className="num">{t('Credits')}</th><th className="num">{t('Price')}</th><th className="num">{t('Sold')}</th><th>{t('State')}</th></tr></thead>
            <tbody>
              {packs.map((p) => (
                <tr key={p.id}>
                  <td>{p.name_en}<div className="muted">{p.key} · {p.name_bn}</div></td>
                  <td className="num">{p.credits} {p.kind.toUpperCase()}</td><td className="num">{taka(p.price_bdt)}</td><td className="num">{p.sold}</td>
                  <td><Pill tone={p.active ? 'ok' : 'neutral'}>{p.active ? t('on sale') : t('off')}</Pill></td>
                </tr>
              ))}
              {packs.length === 0 && <tr><td colSpan={5} className="muted">{t('No packs yet')}</td></tr>}
            </tbody>
          </table>
        </div>
      </Card>
    </main>
  );
}
