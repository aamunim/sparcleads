import { DAY_SETTINGS, dhakaTime } from '@/lib/console';
import { serverSupabase } from '@/lib/supabase/server';
import { Card, ErrorNote, PageHeader } from '@/components/console/ui';
import { savePlatformService, saveSettings } from './actions';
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

type PlatformService = {
  sms: Record<string, string | boolean | undefined>;
  sms_key_set: boolean;
  sms_users: number;
  ai: { claude?: boolean; gemini?: boolean; gemini_model?: string };
  can_change: boolean;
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
  const { data: psData } = await supabase!.rpc('platform_service_get');
  const ps = psData as unknown as PlatformService | null;
  const sms = (k: string) => (typeof ps?.sms[k] === 'string' ? (ps.sms[k] as string) : '');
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

      {ps && (
        <>
          <h2>Platform SMS and AI</h2>
          <p className="muted">
            Institutions can use these instead of their own SMS company or AI key. They pay with credits: one per SMS part, one per AI answer.
            {' '}{ps.sms_users} institution(s) use the platform SMS now.
          </p>
          <form action={savePlatformService} className="stack">
            <fieldset disabled={!ps.can_change}>
              <legend>SMS</legend>
              <label className="check"><input type="checkbox" name="sms_on" defaultChecked={ps.sms.on === true} /> Offer the platform SMS</label>
              <label>Send address
                <input name="sms_send_url" maxLength={1000} defaultValue={sms('send_url')}
                  placeholder="https://…?api_key={api_key}&senderid={sender_id}&number={number}&message={message}" />
              </label>
              <label>Method
                <select name="sms_method" defaultValue={sms('method') || 'GET'}><option>GET</option><option>POST</option></select>
              </label>
              <label>API key<input name="sms_api_key" type="password" autoComplete="off" maxLength={500}
                placeholder={ps.sms_key_set ? 'Saved. Leave empty to keep it.' : ''} /></label>
              <label>Sender ID<input name="sms_sender_id" maxLength={15} defaultValue={sms('sender_id')} /></label>
              <label>Kind
                <select name="sms_sender_kind" defaultValue={sms('sender_kind') || 'masking'}>
                  <option value="masking">Masking (a name)</option><option value="non_masking">Non-masking (a number)</option>
                </select>
              </label>
              <label>Number format
                <select name="sms_number_format" defaultValue={sms('number_format') || '880'}>
                  <option value="0">01…</option><option value="880">8801…</option><option value="+880">+8801…</option>
                </select>
              </label>
              <label>“Sent” pattern in the answer<input name="sms_success_match" maxLength={200} defaultValue={sms('success_match')} /></label>
            </fieldset>
            <fieldset disabled={!ps.can_change}>
              <legend>AI</legend>
              <p className="muted">Turn one on only after its key is set as a secret of the ai-worker function
                (<code>PLATFORM_AI_ANTHROPIC_KEY</code>, <code>PLATFORM_AI_GEMINI_KEY</code>).</p>
              <label className="check"><input type="checkbox" name="ai_claude" defaultChecked={ps.ai.claude === true} /> Claude</label>
              <label className="check"><input type="checkbox" name="ai_gemini" defaultChecked={ps.ai.gemini === true} /> Gemini</label>
              <label>Gemini model<input name="ai_gemini_model" maxLength={80} defaultValue={ps.ai.gemini_model ?? ''} /></label>
            </fieldset>
            <input name="reason" required minLength={3} maxLength={300} placeholder="Reason for the change" disabled={!ps.can_change} />
            <button type="submit" disabled={!ps.can_change}>Save platform SMS and AI</button>
          </form>
        </>
      )}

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
