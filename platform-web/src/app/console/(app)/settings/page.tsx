import { DAY_SETTINGS, dhakaTime } from '@/lib/console';
import { serverSupabase } from '@/lib/supabase/server';
import { Card, ErrorNote, PageHeader } from '@/components/console/ui';
import { saveSettings } from './actions';
import { setBreakGlass } from '../deletions/actions';

type Billing = {
  vat_pct?: number; vat_text?: string; bank?: string; gateways?: string[];
  seller?: { name?: string; address?: string; bin?: string; email?: string; phone?: string };
};
type Settings = {
  values: Record<string, unknown> & { billing?: Billing };
  updated: Record<string, { at: string; by: string | null }>;
  can_billing: boolean;
  can_app: boolean;
};

const DAY_LABELS: Record<(typeof DAY_SETTINGS)[number], string> = {
  trial_days: 'Trial length',
  trial_grace_days: 'Grace after a trial',
  grace_days: 'Grace after a paid period',
  read_only_days: 'Read-only before deletion',
  pending_deletion_days: 'Pending deletion',
  past_due_days: 'Past due before grace',
};

// Platform settings (§8.5.10): billing and lifecycle, and app switches. Each save needs a reason and is audited.
export default async function SettingsPage() {
  const supabase = await serverSupabase();
  const { data, error } = await supabase!.rpc('platform_settings');
  if (error) return <ErrorNote message={error.message} />;
  const s = data as unknown as Settings;
  const v = s.values;
  const { data: bgData } = await supabase!.rpc('platform_break_glass_status');
  const bg = bgData as unknown as { enabled: boolean; can_change: boolean } | null;
  const b: Billing = v.billing ?? {};
  const n = (k: string) => (typeof v[k] === 'number' ? (v[k] as number) : '');
  const when = (k: string) => (s.updated[k] ? `changed ${dhakaTime(s.updated[k].at)} by ${s.updated[k].by ?? '—'}` : '');
  return (
    <main>
      <PageHeader title="Settings" subtitle="Every change needs a reason and is written to the audit log." />

      <h2>Billing and lifecycle</h2>
      {!s.can_billing && <p className="muted">Only staff with billing access can change these.</p>}
      <form action={saveSettings} className="stack">
        <input type="hidden" name="group" value="billing" />
        <fieldset disabled={!s.can_billing}>
          <legend>Invoices <span className="muted">{when('billing')}</span></legend>
          <label>VAT (%)<input name="vat_pct" type="number" min={0} max={50} step="0.01" defaultValue={b.vat_pct ?? 0} /></label>
          <label>VAT wording on invoices<input name="vat_text" maxLength={200} defaultValue={b.vat_text ?? ''} /></label>
          <label>Seller name<input name="seller_name" maxLength={160} defaultValue={b.seller?.name ?? ''} /></label>
          <label>Seller address<input name="seller_address" maxLength={300} defaultValue={b.seller?.address ?? ''} /></label>
          <label>BIN<input name="seller_bin" maxLength={30} defaultValue={b.seller?.bin ?? ''} /></label>
          <label>Billing email<input name="seller_email" type="email" maxLength={120} defaultValue={b.seller?.email ?? ''} /></label>
          <label>Billing phone<input name="seller_phone" maxLength={20} defaultValue={b.seller?.phone ?? ''} /></label>
          <label>Bank transfer details (shown on the payment page)
            <textarea name="bank" rows={4} maxLength={1000} defaultValue={b.bank ?? ''} />
          </label>
          <p className="muted">Online gateways shown on the payment page (turn one on only after its credentials are set as platform secrets):</p>
          {['bkash', 'nagad', 'sslcommerz'].map((g) => (
            <label key={g} className="check"><input type="checkbox" name={`gw_${g}`} defaultChecked={(b.gateways ?? []).includes(g)} /> {g}</label>
          ))}
        </fieldset>
        <fieldset disabled={!s.can_billing}>
          <legend>Lifecycle (days)</legend>
          {DAY_SETTINGS.map((k) => (
            <label key={k}>{DAY_LABELS[k]}<input name={k} type="number" min={0} max={365} defaultValue={n(k)} />
              <span className="muted">{when(k)}</span></label>
          ))}
        </fieldset>
        <fieldset disabled={!s.can_billing}>
          <legend>Plans and credits</legend>
          <label>Proration on upgrade
            <select name="proration" defaultValue={String(v.proration ?? 'day_based')}>
              <option value="day_based">By days left</option>
              <option value="none">None</option>
            </select>
          </label>
          <label>A second payment for a paid invoice
            <select name="duplicate_payment" defaultValue={String(v.duplicate_payment ?? 'credit')}>
              <option value="credit">Keep as credit</option>
              <option value="refund">Refund</option>
            </select>
          </label>
          <label>Bought credits expire after (months)<input name="credit_expiry_months" type="number" min={1} max={120} defaultValue={n('credit_expiry_months')} /></label>
          <label>Low credit alert at (%)<input name="low_balance_pct" type="number" min={0} max={100} defaultValue={n('low_balance_pct')} /></label>
        </fieldset>
        <input name="reason" required minLength={3} maxLength={300} placeholder="Reason for the change" disabled={!s.can_billing} />
        <button type="submit" disabled={!s.can_billing}>Save billing settings</button>
      </form>

      <h2>App</h2>
      <form action={saveSettings} className="stack">
        <input type="hidden" name="group" value="app" />
        <fieldset disabled={!s.can_app}>
          <label className="check"><input type="checkbox" name="self_serve_signup" defaultChecked={v.self_serve_signup === true} /> People can create an institution themselves</label>
          <label>Institutions one person may create<input name="max_institutions_per_person" type="number" min={1} max={100} defaultValue={n('max_institutions_per_person')} /></label>
          <label>Oldest app version allowed (version code)<input name="min_supported_version_code" type="number" min={1} defaultValue={n('min_supported_version_code')} /></label>
          <label>Oldest app version that gets push (version code)<input name="min_push_version_code" type="number" min={1} defaultValue={n('min_push_version_code')} /></label>
        </fieldset>
        <input name="reason" required minLength={3} maxLength={300} placeholder="Reason for the change" disabled={!s.can_app} />
        <button type="submit" disabled={!s.can_app}>Save app settings</button>
      </form>
      <Card title="Break-glass" className="danger">
        <p className="muted">
          Lets staff with <code>platform.break_glass</code> open one hour of support access without the Super Admin&apos;s yes. Keep it off
          unless there is an incident. It is now <strong>{bg?.enabled ? 'on' : 'off'}</strong>.
        </p>
        {bg?.can_change && (
          <form action={setBreakGlass} className="row">
            <input type="hidden" name="on" value={bg.enabled ? 'false' : 'true'} />
            <input name="reason" required minLength={3} maxLength={300} placeholder="Reason" />
            <button type="submit" className={bg.enabled ? undefined : 'danger'}>{bg.enabled ? 'Turn off' : 'Turn on'}</button>
          </form>
        )}
      </Card>
    </main>
  );
}
