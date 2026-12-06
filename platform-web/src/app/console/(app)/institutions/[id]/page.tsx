import { GRANT_STATE, canSuspend, dhakaTime, statusLabel } from '@/lib/console';
import { serverSupabase } from '@/lib/supabase/server';
import { SuspendForm } from './SuspendForm';
import { savePack } from '../../packs/actions';
import { setPlan } from '../../plans/actions';
import { adjustBilling } from '../../billing/actions';
import { requestSupport } from './support/actions';
import { addNote, adjustCredits } from '../actions';
import { breakGlass, requestDelete } from '../../deletions/actions';

type Props = { params: Promise<{ id: string }>; searchParams: Promise<{ pack?: string; msg?: string }> };

type Usage = {
  plan: { key: string; name: string; version: number; period: string; renews_at: string | null; auto_renew?: boolean; next?: string | null; next_at?: string | null } | null;
  meters: { meter: string; used: number; max: number | null; mode: string; level: string }[];
  flags: Record<string, boolean>;
  grants: { id: string; purpose: string; access: string; state: string; requested_by: string | null; requested_at: string; ends_at: string | null }[];
};

type Detail = {
  institution: { id: string; name: string; slug: string; status: string; created_at: string; paid_until?: string | null; trial_ends_at?: string | null };
  account_owner: { email: string; full_name: string | null } | null;
  members_by_role: Record<string, number>;
  pending_invites: { id: string; method: string; target: string | null; role_key: string; expires_at: string }[];
  history: { action: string; at: string; reason: string | null; by: string | null }[];
};

type Overview = {
  row: { health: number; types: string[]; owner: string | null } | null;
  notes: { id: string; body: string; at: string; by: string | null }[];
  status_history: { at: string; from: string | null; to: string; reason: string | null; by_platform: boolean; by: string | null }[];
};

// Institution detail (§8.4.4, Overview and Members tabs): counts and names only, never lead data.
type Credits = {
  wallets: Record<string, number>;
  ledger: { kind: string; delta: number; reason: string; ref: string | null; at: string }[];
};

export default async function InstitutionPage({ params, searchParams }: Props) {
  const { id } = await params;
  const { pack, msg } = await searchParams;
  const supabase = await serverSupabase();
  const { data, error } = await supabase!.rpc('platform_institution_detail', { p_id: id });
  if (error) return <main><p role="alert" className="error">{error.message}</p></main>;
  const d = data as Detail;
  const { data: u } = await supabase!.rpc('platform_institution_usage', { p_institution: id });
  const usage = u as unknown as Usage | null;
  const { data: pl } = await supabase!.rpc('platform_plans');
  const plans = (pl ?? []) as unknown as { key: string; name_en: string; version: number }[];
  const { data: ov } = await supabase!.rpc('platform_institution_overview', { p_institution: id });
  const overview = ov as unknown as Overview | null;
  const { data: cr } = await supabase!.rpc('platform_institution_credits', { p_institution: id });
  const credits = cr as unknown as Credits | null;
  const { data: bgData } = await supabase!.rpc('platform_break_glass_status');
  const bg = bgData as unknown as { enabled: boolean; can_use: boolean } | null;
  const status = d.institution.status;
  return (
    <main className="wide">
      <h1>{d.institution.name}</h1>
      <p className="muted">{d.institution.slug} · {statusLabel(status)}</p>
      {overview?.row && <p className="muted">Health {overview.row.health} · {overview.row.types.join(', ') || 'no type yet'}</p>}
      <h2>Account owner</h2>
      <p>{d.account_owner ? `${d.account_owner.full_name ?? ''} ${d.account_owner.email}` : 'Not joined yet'}</p>
      <h2>Status history</h2>
      <ul>
        {(overview?.status_history ?? []).map((h, i) => (
          <li key={i}>{dhakaTime(h.at)} · {statusLabel(h.from ?? '')} → {statusLabel(h.to)}{h.reason ? ` · ${h.reason}` : ''}{h.by ? ` · ${h.by}` : h.by_platform ? ' · platform' : ' · system'}</li>
        ))}
        {(overview?.status_history ?? []).length === 0 && <li>No changes yet</li>}
      </ul>
      <h2>Internal notes</h2>
      <p className="muted">Platform staff only; the institution never sees these.</p>
      <ul>
        {(overview?.notes ?? []).map((n) => <li key={n.id}>{dhakaTime(n.at)} · {n.by ?? '—'}: {n.body}</li>)}
      </ul>
      <form action={addNote} className="row">
        <input type="hidden" name="institution" value={d.institution.id} />
        <textarea name="body" required maxLength={2000} rows={2} placeholder="Add a note" />
        <button type="submit">Add note</button>
      </form>
      <h2>Members</h2>
      <ul>
        {Object.entries(d.members_by_role).map(([role, n]) => <li key={role}>{role}: {n}</li>)}
        {Object.keys(d.members_by_role).length === 0 && <li>No members yet</li>}
      </ul>
      <h2>Pending invites</h2>
      <ul>
        {d.pending_invites.map((v) => (
          <li key={v.id}>{v.role_key} · {v.target ?? 'link'} · until {new Date(v.expires_at).toLocaleDateString('en-GB', { timeZone: 'Asia/Dhaka' })}</li>
        ))}
        {d.pending_invites.length === 0 && <li>None</li>}
      </ul>
      {(canSuspend(status) || status === 'suspended') && (
        <>
          <h2>{status === 'suspended' ? 'Enable' : 'Suspend'}</h2>
          <SuspendForm id={d.institution.id} suspended={status === 'suspended'} />
        </>
      )}
      {msg && <p role="status">{msg}</p>}
      <h2>Plan and usage</h2>
      <p>{usage?.plan ? `${usage.plan.name} v${usage.plan.version} · ${usage.plan.period}${usage.plan.renews_at ? ` · renews ${dhakaTime(usage.plan.renews_at)}` : ''}${usage.plan.auto_renew === false ? ' · auto-renew off' : ''}${usage.plan.next ? ` · changes to ${usage.plan.next} on ${dhakaTime(usage.plan.next_at)}` : ''}` : 'No plan (no limits)'}</p>
      <table>
        <thead><tr><th>Meter</th><th>Used</th><th>Limit</th></tr></thead>
        <tbody>
          {(usage?.meters ?? []).map((m) => (
            <tr key={m.meter} className={m.level === 'full' ? 'error' : undefined}>
              <td>{m.meter}</td><td>{m.used}</td><td>{m.max ?? '∞'}{m.max != null ? ` (${m.mode})` : ''}</td>
            </tr>
          ))}
        </tbody>
      </table>
      <form action={setPlan} className="row">
        <input type="hidden" name="institution" value={d.institution.id} />
        <select name="plan" required defaultValue={usage?.plan?.key ?? ''}>
          <option value="">Plan…</option>
          {plans.map((p) => <option key={p.key} value={p.key}>{p.name_en} v{p.version}</option>)}
        </select>
        <select name="period" defaultValue={usage?.plan?.period ?? 'monthly'}>
          <option value="monthly">monthly</option>
          <option value="yearly">yearly</option>
        </select>
        <label>Renews<input type="date" name="renews_at" /></label>
        <input name="reason" required minLength={3} placeholder="Reason" />
        <button type="submit">Set plan</button>
      </form>
      <h2>Billing</h2>
      <p className="muted">
        Paid until {dhakaTime(d.institution.paid_until) || '—'} · trial ends {dhakaTime(d.institution.trial_ends_at) || '—'} ·{' '}
        <a href="/console/billing">Invoices</a>
      </p>
      <form action={adjustBilling} className="row">
        <input type="hidden" name="institution" value={d.institution.id} />
        <select name="kind" defaultValue="extend_trial">
          <option value="extend_trial">Extend trial</option>
          <option value="extend_period">Extend paid period</option>
        </select>
        <label>Days<input type="number" name="days" min={1} max={365} required defaultValue={7} /></label>
        <input name="reason" required minLength={3} placeholder="Reason" />
        <button type="submit">Adjust</button>
      </form>
      <h2>Credits</h2>
      <p className="muted">
        SMS {credits?.wallets?.sms ?? 0} · AI {credits?.wallets?.ai ?? 0}
      </p>
      {credits && credits.ledger.length > 0 && (
        <table>
          <thead>
            <tr><th>When</th><th>Kind</th><th>Change</th><th>Reason</th><th>Ref</th></tr>
          </thead>
          <tbody>
            {credits.ledger.map((l, i) => (
              <tr key={i}>
                <td>{dhakaTime(l.at)}</td>
                <td>{l.kind}</td>
                <td>{l.delta > 0 ? `+${l.delta}` : l.delta}</td>
                <td>{l.reason}</td>
                <td>{l.ref ?? ''}</td>
              </tr>
            ))}
          </tbody>
        </table>
      )}
      <form action={adjustCredits} className="row">
        <input type="hidden" name="institution" value={d.institution.id} />
        <select name="kind" defaultValue="sms">
          <option value="sms">SMS</option>
          <option value="ai">AI</option>
        </select>
        <label>Change<input type="number" name="delta" required step={1} placeholder="+100 or -50" /></label>
        <input name="reason" required minLength={3} placeholder="Reason" />
        <button type="submit">Adjust credits</button>
      </form>
      <h2>Feature flags here</h2>
      <p className="muted">
        {Object.entries(usage?.flags ?? {}).map(([k, on]) => `${k}: ${on ? 'on' : 'off'}`).join(' · ') || 'No flags'} · <a href="/console/flags">Change</a>
      </p>
      <h2>Support access</h2>
      <ul>
        {(usage?.grants ?? []).map((g) => (
          <li key={g.id}>
            {dhakaTime(g.requested_at)} · {g.requested_by ?? '—'} · {g.access} · {GRANT_STATE[g.state] ?? g.state}
            {g.state === 'active' && <> · until {dhakaTime(g.ends_at)} · <a href={`/console/institutions/${d.institution.id}/support`}>Open</a></>}
            <div className="muted">{g.purpose}</div>
          </li>
        ))}
        {(usage?.grants ?? []).length === 0 && <li>No requests yet</li>}
      </ul>
      <form action={requestSupport} className="stack">
        <input type="hidden" name="institution" value={d.institution.id} />
        <label>Why you need access<input name="purpose" required minLength={5} maxLength={300} placeholder="Fix the stage names they asked about" /></label>
        <select name="access" defaultValue="view">
          <option value="view">See only</option>
          <option value="fix">See and fix</option>
        </select>
        <select name="role" defaultValue="admin">
          <option value="admin">as Admin</option>
          <option value="manager">as Manager</option>
          <option value="counsellor">as Counsellor</option>
          <option value="viewer">as Viewer</option>
        </select>
        <select name="hours" defaultValue="4">
          <option value="1">1 hour</option>
          <option value="4">4 hours</option>
          <option value="24">24 hours</option>
        </select>
        <button type="submit">Ask the Super Admin</button>
      </form>
      {bg?.enabled && bg.can_use && (
        <form action={breakGlass} className="stack">
          <h3>Break-glass</h3>
          <p className="muted">Opens access for one hour at once, without the Super Admin&apos;s yes. They are told at once and it is audited.</p>
          <input type="hidden" name="institution" value={d.institution.id} />
          <label>Emergency reason<input name="reason" required minLength={10} maxLength={300} /></label>
          <select name="access" defaultValue="view">
            <option value="view">See only</option>
            <option value="fix">See and fix</option>
          </select>
          <button type="submit" className="danger">Open emergency access</button>
        </form>
      )}
      <h2>Save setup as a pack</h2>
      {pack && <p role="status">{pack}</p>}
      <form action={savePack} className="stack">
        <input type="hidden" name="institution" value={d.institution.id} />
        <label>Pack name<input name="name" required maxLength={80} placeholder="Private university (Dhaka)" /></label>
        <label>Note<input name="note" maxLength={500} /></label>
        <button type="submit">Save pack</button>
      </form>
      {status !== 'deleted' && status !== 'deleting' && (
        <>
          <h2>Delete now</h2>
          <p className="muted">
            Needs a second platform admin to approve on <a href="/console/deletions">Deletions</a> within 48 hours. Everything is deleted
            at once; offer the owner an export first.
          </p>
          <form action={requestDelete} className="stack">
            <input type="hidden" name="institution" value={d.institution.id} />
            <label>Type the name to confirm<input name="name_confirm" required placeholder={d.institution.name} /></label>
            <label>Reason<input name="reason" required minLength={10} maxLength={500} /></label>
            <button type="submit" className="danger">Ask to delete</button>
          </form>
        </>
      )}
      <h2>History</h2>
      <ul>
        {d.history.map((h, i) => (
          <li key={i}>{new Date(h.at).toLocaleString('en-GB', { timeZone: 'Asia/Dhaka' })} · {h.action} · {h.by ?? '—'}{h.reason ? ` · ${h.reason}` : ''}</li>
        ))}
        {d.history.length === 0 && <li>Nothing yet</li>}
      </ul>
    </main>
  );
}
