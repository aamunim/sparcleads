import { Fragment } from 'react';
import { GRANT_STATE, canRestore, canSuspend, dhakaTime, statusLabel } from '@/lib/console';
import { INSTITUTION_TABS, healthTone, initials, institutionTab, invoiceTone, taka, type InstitutionTab } from '@/lib/consoleUi';
import { serverSupabase } from '@/lib/supabase/server';
import { Drawer } from '@/components/console/Drawer';
import { Card, Empty, ErrorNote, Meter, PageHeader, Pill, StatusPill, Tabs } from '@/components/console/ui';
import { SuspendForm } from './SuspendForm';
import { savePack } from '../../packs/actions';
import { setPlan } from '../../plans/actions';
import { adjustBilling } from '../../billing/actions';
import { requestSupport } from './support/actions';
import { addNote, adjustCredits, restoreInstitution } from '../actions';
import { breakGlass, requestDelete } from '../../deletions/actions';
import { getT } from '@/lib/consoleLang';

type Props = { params: Promise<{ id: string }>; searchParams: Promise<{ tab?: string }> };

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

type Credits = {
  wallets: Record<string, number>;
  ledger: { kind: string; delta: number; reason: string; ref: string | null; at: string }[];
};

type Invoice = { id: string; number: string; kind: string; period: string; total: number; status: string; plan: string | null; due_at: string | null; paid_at: string | null; created_at: string; page_path: string };

const METER_LABEL: Record<string, string> = { members: 'Staff users', open_leads: 'Open leads', branches: 'Branches', levels: 'Levels', sms_month: 'SMS this month', voice_month: 'Transcript minutes this month' };
const day = (iso: string | null | undefined) => (iso ? new Date(iso).toLocaleDateString('en-GB', { timeZone: 'Asia/Dhaka', day: 'numeric', month: 'short', year: 'numeric' }) : '—');

function Tab({ value }: { value: InstitutionTab }) {
  return <input type="hidden" name="tab" value={value} />;
}

// Institution detail (§8.4.4, D222): a header with the state at a glance, then tabs. Counts and names only, never lead data.
export default async function InstitutionPage({ params, searchParams }: Props) {
  const tr = await getT();
  const { id } = await params;
  const tab = institutionTab((await searchParams).tab);
  const supabase = await serverSupabase();
  const { data, error } = await supabase!.rpc('platform_institution_detail', { p_id: id });
  if (error) return <ErrorNote message={error.message} retry={`/console/institutions/${id}`} />;
  const d = data as Detail;
  const [{ data: u }, { data: pl }, { data: ov }, { data: cr }, { data: bgData }, inv] = await Promise.all([
    supabase!.rpc('platform_institution_usage', { p_institution: id }),
    supabase!.rpc('platform_plans'),
    supabase!.rpc('platform_institution_overview', { p_institution: id }),
    supabase!.rpc('platform_institution_credits', { p_institution: id }),
    supabase!.rpc('platform_break_glass_status'),
    tab === 'billing' ? supabase!.rpc('platform_invoices', { p_institution: id }) : Promise.resolve({ data: null }),
  ]);
  const usage = u as unknown as Usage | null;
  const plans = (pl ?? []) as unknown as { key: string; name_en: string; version: number }[];
  const overview = ov as unknown as Overview | null;
  const credits = cr as unknown as Credits | null;
  const bg = bgData as unknown as { enabled: boolean; can_use: boolean } | null;
  const invoices = (inv.data ?? []) as unknown as Invoice[];
  const inst = d.institution;
  const status = inst.status;
  const health = overview?.row?.health;
  const notes = overview?.notes ?? [];
  const statusHistory = overview?.status_history ?? [];
  const grants = usage?.grants ?? [];
  const activeGrants = grants.filter((g) => g.state === 'active' || g.state === 'requested').length;
  const base = `/console/institutions/${inst.id}`;
  const trialLeft = inst.trial_ends_at && status === 'trial' ? Math.ceil((new Date(inst.trial_ends_at).getTime() - Date.now()) / 86_400_000) : null;
  const planText = usage?.plan
    ? `${usage.plan.name} v${usage.plan.version} · ${tr(usage.plan.period)}${usage.plan.renews_at ? tr(' · renews {0}', day(usage.plan.renews_at)) : ''}${usage.plan.auto_renew === false ? tr(' · auto-renew off') : ''}${usage.plan.next ? tr(' · changes to {0} on {1}', usage.plan.next, day(usage.plan.next_at)) : ''}`
    : tr('No plan (no limits)');

  const extendForm = (t: InstitutionTab) => (
    <form action={adjustBilling} className="stack">
      <input type="hidden" name="institution" value={inst.id} />
      <Tab value={t} />
      <label>{tr('What to extend')}
        <select name="kind" defaultValue={status === 'trial' ? 'extend_trial' : 'extend_period'}>
          <option value="extend_trial">{tr('Trial')}</option>
          <option value="extend_period">{tr('Paid period')}</option>
        </select>
      </label>
      <label>{tr('Days')}<input type="number" name="days" min={1} max={365} required defaultValue={7} /></label>
      <label>{tr('Reason')}<input name="reason" required minLength={3} placeholder={tr('Onboarding call, waiting for payment…')} /></label>
      <button type="submit">{tr('Extend')}</button>
    </form>
  );
  const noteForm = (t: InstitutionTab) => (
    <form action={addNote} className="stack">
      <input type="hidden" name="institution" value={inst.id} />
      <Tab value={t} />
      <label>{tr('Note')}<textarea name="body" required maxLength={2000} rows={4} placeholder={tr('Only platform staff see this')} /></label>
      <button type="submit">{tr('Add note')}</button>
    </form>
  );

  return (
    <main>
      <PageHeader
        crumbs={<><a href="/console">{tr('Institutions')}</a> / {inst.name}</>}
        title={
          <span style={{ display: 'flex', alignItems: 'center', gap: 14 }}>
            <span className="initials lg">{initials(inst.name)}</span>
            <span>{inst.name}</span>
          </span>
        }
        subtitle={
          <span style={{ display: 'flex', flexWrap: 'wrap', gap: 8, alignItems: 'center' }}>
            <StatusPill status={status} />
            {trialLeft != null && <Pill tone={trialLeft <= 3 ? 'warn' : 'info'}>{trialLeft > 0 ? tr('{0} day{1} of trial left', trialLeft, trialLeft === 1 ? '' : 's') : tr('Trial ended')}</Pill>}
            {health != null && <Pill tone={healthTone(health)}>{tr('Health')} {health}</Pill>}
            {usage?.plan && <Pill tone="teal">{usage.plan.name}</Pill>}
            <span className="muted">{inst.slug} · {d.account_owner ? (d.account_owner.full_name ? `${d.account_owner.full_name} · ${d.account_owner.email}` : d.account_owner.email) : tr('Owner not joined yet')} {tr('· joined')} {day(inst.created_at)}</span>
          </span>
        }
        actions={
          <>
            <Drawer label={tr('Add note')} title={tr('Internal note')}>{noteForm(tab)}</Drawer>
            <Drawer label={status === 'trial' ? tr('Extend trial') : tr('Extend period')} title={tr('Extend trial or paid period')}>{extendForm(tab)}</Drawer>
            <a className="btn" href={`${base}?tab=support`}>{tr('Support access')}</a>
          </>
        }
      />

      <Tabs label={tr('Institution sections')} active={tab}
        items={INSTITUTION_TABS.map((t) => ({
          key: t.key, label: tr(t.label), href: t.key === 'overview' ? base : `${base}?tab=${t.key}`, danger: t.key === 'danger',
          count: t.key === 'notes' ? notes.length || null : t.key === 'support' ? activeGrants || null : null,
        }))} />

      {tab === 'overview' && (
        <>
          {(usage?.meters ?? []).length > 0 && (
            <div className="kpis">
              {usage!.meters.map((m) => (
                <div className="card kpi" key={m.meter}>
                  <span className="label">{tr(METER_LABEL[m.meter] ?? m.meter)}</span>
                  <span className="value">{m.used.toLocaleString('en-IN')}{m.max != null && <span className="muted" style={{ fontSize: 14, fontWeight: 500 }}> / {m.max.toLocaleString('en-IN')}</span>}</span>
                  <Meter used={m.used} max={m.max} />
                  <span className="muted">{m.max == null ? tr('No limit') : tr('{0} limit', m.mode)}</span>
                </div>
              ))}
            </div>
          )}
          <div className="split">
            <div className="main-col">
              <Card title={tr('Status changes')} actions={<a href={`${base}?tab=notes`}>{tr('All')}</a>}>
                {statusHistory.length === 0 ? <p className="muted">{tr('No changes yet')}</p> : (
                  <ul className="timeline">
                    {statusHistory.slice(0, 6).map((h, i) => (
                      <li key={i}>
                        <div>{tr(statusLabel(h.from ?? '')) || tr('New')} → <strong>{tr(statusLabel(h.to))}</strong>{h.reason ? ` · ${h.reason}` : ''}</div>
                        <div className="muted">{dhakaTime(h.at)} · {h.by ?? tr(h.by_platform ? 'platform' : 'system')}</div>
                      </li>
                    ))}
                  </ul>
                )}
              </Card>
              <Card title={tr('Recent activity')} actions={<a href={`${base}?tab=history`}>{tr('All')}</a>}>
                {d.history.length === 0 ? <p className="muted">{tr('Nothing yet')}</p> : (
                  <ul className="timeline">
                    {d.history.slice(0, 6).map((h, i) => (
                      <li key={i}>
                        <div><strong>{h.by ?? tr('System')}</strong> · {h.action}{h.reason ? ` · ${h.reason}` : ''}</div>
                        <div className="muted">{dhakaTime(h.at)}</div>
                      </li>
                    ))}
                  </ul>
                )}
              </Card>
            </div>
            <div className="side-col">
              <Card title={tr('Plan')}>
                <p>{planText}</p>
                <dl className="kv">
                  <dt>{tr('Paid until')}</dt><dd>{day(inst.paid_until)}</dd>
                  <dt>{tr('Trial ends')}</dt><dd>{day(inst.trial_ends_at)}</dd>
                  <dt>{tr('SMS credits')}</dt><dd>{(credits?.wallets?.sms ?? 0).toLocaleString('en-IN')}</dd>
                  <dt>{tr('AI credits')}</dt><dd>{(credits?.wallets?.ai ?? 0).toLocaleString('en-IN')}</dd>
                </dl>
              </Card>
              <Card title={tr('Team')}>
                <dl className="kv">
                  {Object.entries(d.members_by_role).map(([role, n]) => <Fragment key={role}><dt>{role}</dt><dd>{n}</dd></Fragment>)}
                  <dt>{tr('Pending invites')}</dt><dd>{d.pending_invites.length}</dd>
                </dl>
                {d.pending_invites.length > 0 && (
                  <ul className="list">
                    {d.pending_invites.map((v) => (
                      <li key={v.id}><span className="grow">{tr(v.role_key)} · {v.target ?? tr('link')}</span><span className="muted">{tr('until')} {day(v.expires_at)}</span></li>
                    ))}
                  </ul>
                )}
              </Card>
              <Card title={tr('Internal notes')} actions={<span className="muted">{tr('staff only')}</span>}>
                {notes.length === 0 ? <p className="muted">{tr('No notes yet')}</p> : notes.slice(0, 3).map((n) => (
                  <div key={n.id} className="note">{n.body}<div className="muted">{n.by ?? '—'} · {dhakaTime(n.at)}</div></div>
                ))}
                <Drawer label={tr('Add note')} title={tr('Internal note')} variant="ghost">{noteForm('overview')}</Drawer>
              </Card>
              <Card title={tr('Reuse this setup')}>
                <p className="muted">{tr('Save this institution\'s lists, stages and settings as a config pack for new institutions.')}</p>
                <Drawer label={tr('Save as pack')} title={tr('Save setup as a pack')}>
                  <form action={savePack} className="stack">
                    <input type="hidden" name="institution" value={inst.id} />
                    <label>{tr('Pack name')}<input name="name" required maxLength={80} placeholder={tr('Private university (Dhaka)')} /></label>
                    <label>{tr('Note')}<input name="note" maxLength={500} /></label>
                    <button type="submit">{tr('Save pack')}</button>
                  </form>
                </Drawer>
              </Card>
            </div>
          </div>
        </>
      )}

      {tab === 'plan' && (
        <div className="split">
          <div className="main-col">
            <Card title={tr('Usage against the plan')} flush>
              <div className="table-wrap">
                <table>
                  <thead><tr><th>{tr('Meter')}</th><th className="num">{tr('Used')}</th><th className="num">{tr('Limit')}</th><th style={{ width: '30%' }}>{tr('Level')}</th></tr></thead>
                  <tbody>
                    {(usage?.meters ?? []).map((m) => (
                      <tr key={m.meter} className={m.level === 'full' ? 'row-danger' : undefined}>
                        <td>{tr(METER_LABEL[m.meter] ?? m.meter)}</td>
                        <td className="num">{m.used}</td>
                        <td className="num">{m.max ?? '∞'}{m.max != null ? ` (${m.mode})` : ''}</td>
                        <td><Meter used={m.used} max={m.max} /></td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
            </Card>
            <Card title={tr('Feature flags here')} actions={<a href="/console/flags">{tr('Change')}</a>}>
              <div className="filters">
                {Object.entries(usage?.flags ?? {}).map(([k, on]) => <Pill key={k} tone={on ? 'ok' : 'neutral'}>{k}: {tr(on ? 'on' : 'off')}</Pill>)}
                {Object.keys(usage?.flags ?? {}).length === 0 && <span className="muted">{tr('No flags')}</span>}
              </div>
            </Card>
          </div>
          <div className="side-col">
            <Card title={tr('Current plan')}><p>{planText}</p></Card>
            <Card title={tr('Change plan')}>
              <form action={setPlan} className="stack">
                <input type="hidden" name="institution" value={inst.id} />
                <Tab value="plan" />
                <label>{tr('Plan')}
                  <select name="plan" required defaultValue={usage?.plan?.key ?? ''}>
                    <option value="">{tr('Choose…')}</option>
                    {plans.map((p) => <option key={p.key} value={p.key}>{p.name_en} v{p.version}</option>)}
                  </select>
                </label>
                <label>{tr('Period')}
                  <select name="period" defaultValue={usage?.plan?.period ?? 'monthly'}>
                    <option value="monthly">{tr('Monthly')}</option>
                    <option value="yearly">{tr('Yearly')}</option>
                  </select>
                </label>
                <label>{tr('Renews on (optional)')}<input type="date" name="renews_at" /></label>
                <label>{tr('Reason')}<input name="reason" required minLength={3} /></label>
                <button type="submit">{tr('Set plan')}</button>
              </form>
            </Card>
          </div>
        </div>
      )}

      {tab === 'billing' && (
        <div className="split">
          <div className="main-col">
            <Card title={tr('Invoices')} flush actions={<a href="/console/billing">{tr('All invoices')}</a>}>
              {invoices.length === 0 ? <Empty title={tr('No invoices yet')} /> : (
                <div className="table-wrap">
                  <table>
                    <thead><tr><th>{tr('Invoice')}</th><th>{tr('Plan')}</th><th className="num">{tr('Total')}</th><th>{tr('State')}</th><th>{tr('Date')}</th></tr></thead>
                    <tbody>
                      {invoices.map((i) => (
                        <tr key={i.id}>
                          <td><a href={i.page_path} target="_blank" rel="noreferrer">{i.number}</a><div className="muted">{tr(i.kind ?? '')}</div></td>
                          <td>{i.plan ?? '—'}<div className="muted">{tr(i.period ?? '')}</div></td>
                          <td className="num">{taka(i.total)}</td>
                          <td><Pill tone={invoiceTone(i.status, i.due_at)}>{tr(i.status ?? '')}</Pill></td>
                          <td className="muted">{i.status === 'paid' ? tr('paid {0}', day(i.paid_at)) : i.due_at ? tr('due {0}', day(i.due_at)) : day(i.created_at)}</td>
                        </tr>
                      ))}
                    </tbody>
                  </table>
                </div>
              )}
            </Card>
          </div>
          <div className="side-col">
            <Card title={tr('Dates')}>
              <dl className="kv">
                <dt>{tr('Paid until')}</dt><dd>{dhakaTime(inst.paid_until) || '—'}</dd>
                <dt>{tr('Trial ends')}</dt><dd>{dhakaTime(inst.trial_ends_at) || '—'}</dd>
              </dl>
            </Card>
            <Card title={tr('Extend')}>{extendForm('billing')}</Card>
          </div>
        </div>
      )}

      {tab === 'credits' && (
        <div className="split">
          <div className="main-col">
            <div className="kpis">
              <div className="card kpi"><span className="label">{tr('SMS credits')}</span><span className="value">{(credits?.wallets?.sms ?? 0).toLocaleString('en-IN')}</span></div>
              <div className="card kpi"><span className="label">{tr('AI credits')}</span><span className="value">{(credits?.wallets?.ai ?? 0).toLocaleString('en-IN')}</span></div>
            </div>
            <Card title={tr('Ledger')} flush>
              {!credits || credits.ledger.length === 0 ? <Empty title={tr('No credit changes yet')} /> : (
                <div className="table-wrap">
                  <table>
                    <thead><tr><th>{tr('When')}</th><th>{tr('Kind')}</th><th className="num">{tr('Change')}</th><th>{tr('Reason')}</th><th>{tr('Ref')}</th></tr></thead>
                    <tbody>
                      {credits.ledger.map((l, i) => (
                        <tr key={i}>
                          <td className="muted">{dhakaTime(l.at)}</td>
                          <td>{tr(l.kind ?? '')}</td>
                          <td className={`num ${l.delta > 0 ? 'up' : 'down'}`}>{l.delta > 0 ? `+${l.delta}` : l.delta}</td>
                          <td>{tr(l.reason ?? '')}</td>
                          <td className="muted">{l.ref ?? ''}</td>
                        </tr>
                      ))}
                    </tbody>
                  </table>
                </div>
              )}
            </Card>
          </div>
          <div className="side-col">
            <Card title={tr('Adjust credits')}>
              <form action={adjustCredits} className="stack">
                <input type="hidden" name="institution" value={inst.id} />
                <Tab value="credits" />
                <label>{tr('Wallet')}
                  <select name="kind" defaultValue="sms">
                    <option value="sms">{tr('SMS')}</option>
                    <option value="ai">{tr('AI')}</option>
                  </select>
                </label>
                <label>{tr('Change')}<input type="number" name="delta" required step={1} placeholder={tr('+100 or -50')} /></label>
                <label>{tr('Reason')}<input name="reason" required minLength={3} /></label>
                <button type="submit">{tr('Adjust credits')}</button>
              </form>
            </Card>
          </div>
        </div>
      )}

      {tab === 'support' && (
        <div className="split">
          <div className="main-col">
            <Card title={tr('Access requests')}>
              {grants.length === 0 ? <p className="muted">{tr('No requests yet')}</p> : (
                <ul className="list">
                  {grants.map((g) => (
                    <li key={g.id}>
                      <div className="grow">
                        <div><strong>{g.requested_by ?? '—'}</strong> · {g.access === 'fix' ? tr('see and fix') : tr('see only')} · {dhakaTime(g.requested_at)}</div>
                        <div className="muted">{g.purpose}</div>
                      </div>
                      <Pill tone={g.state === 'active' ? 'ok' : g.state === 'requested' ? 'info' : g.state === 'denied' ? 'danger' : 'neutral'}>{GRANT_STATE[g.state] ?? g.state}</Pill>
                      {g.state === 'active' && <a className="btn small" href={`${base}/support`}>{tr('Open until')} {dhakaTime(g.ends_at)}</a>}
                    </li>
                  ))}
                </ul>
              )}
            </Card>
          </div>
          <div className="side-col">
            <Card title={tr('Ask for access')}>
              <p className="muted">{tr('The institution\'s Super Admin says yes or no in the app.')}</p>
              <form action={requestSupport} className="stack">
                <input type="hidden" name="institution" value={inst.id} />
                <Tab value="support" />
                <label>{tr('Why you need access')}<input name="purpose" required minLength={5} maxLength={300} placeholder={tr('Fix the stage names they asked about')} /></label>
                <label>{tr('Access')}
                  <select name="access" defaultValue="view">
                    <option value="view">{tr('See only')}</option>
                    <option value="fix">{tr('See and fix')}</option>
                  </select>
                </label>
                <label>{tr('Act as')}
                  <select name="role" defaultValue="admin">
                    <option value="admin">{tr('Admin')}</option>
                    <option value="manager">{tr('Manager')}</option>
                    <option value="counsellor">{tr('Counsellor')}</option>
                    <option value="viewer">{tr('Viewer')}</option>
                  </select>
                </label>
                <label>{tr('For')}
                  <select name="hours" defaultValue="4">
                    <option value="1">{tr('1 hour')}</option>
                    <option value="4">{tr('4 hours')}</option>
                    <option value="24">{tr('24 hours')}</option>
                  </select>
                </label>
                <button type="submit">{tr('Ask the Super Admin')}</button>
              </form>
            </Card>
            {bg?.enabled && bg.can_use && (
              <Card title={tr('Break-glass')} className="danger">
                <p className="muted">{tr('Opens access for one hour at once, without the Super Admin\'s yes. They are told at once and it is audited.')}</p>
                <Drawer label={tr('Open emergency access')} title={tr('Break-glass access')} variant="danger-outline">
                  <form action={breakGlass} className="stack">
                    <input type="hidden" name="institution" value={inst.id} />
                    <Tab value="support" />
                    <label>{tr('Emergency reason')}<input name="reason" required minLength={10} maxLength={300} /></label>
                    <label>{tr('Access')}
                      <select name="access" defaultValue="view">
                        <option value="view">{tr('See only')}</option>
                        <option value="fix">{tr('See and fix')}</option>
                      </select>
                    </label>
                    <button type="submit" className="danger">{tr('Open emergency access')}</button>
                  </form>
                </Drawer>
              </Card>
            )}
          </div>
        </div>
      )}

      {tab === 'notes' && (
        <div className="split">
          <div className="main-col">
            <Card title={tr('Internal notes')} actions={<span className="muted">{tr('platform staff only; the institution never sees these')}</span>}>
              {notes.length === 0 ? <p className="muted">{tr('No notes yet')}</p> : notes.map((n) => (
                <div key={n.id} className="note">{n.body}<div className="muted">{n.by ?? '—'} · {dhakaTime(n.at)}</div></div>
              ))}
            </Card>
            <Card title={tr('Status history')}>
              {statusHistory.length === 0 ? <p className="muted">{tr('No changes yet')}</p> : (
                <ul className="timeline">
                  {statusHistory.map((h, i) => (
                    <li key={i}>
                      <div>{tr(statusLabel(h.from ?? '')) || tr('New')} → <strong>{tr(statusLabel(h.to))}</strong>{h.reason ? ` · ${h.reason}` : ''}</div>
                      <div className="muted">{dhakaTime(h.at)} · {h.by ?? tr(h.by_platform ? 'platform' : 'system')}</div>
                    </li>
                  ))}
                </ul>
              )}
            </Card>
          </div>
          <div className="side-col"><Card title={tr('Add a note')}>{noteForm('notes')}</Card></div>
        </div>
      )}

      {tab === 'history' && (
        <Card title={tr('Everything the platform did here')}>
          {d.history.length === 0 ? <p className="muted">{tr('Nothing yet')}</p> : (
            <ul className="timeline">
              {d.history.map((h, i) => (
                <li key={i}>
                  <div><strong>{h.by ?? tr('System')}</strong> · {h.action}{h.reason ? ` · ${h.reason}` : ''}</div>
                  <div className="muted">{dhakaTime(h.at)}</div>
                </li>
              ))}
            </ul>
          )}
        </Card>
      )}

      {tab === 'danger' && (
        <div className="grid">
          {canRestore(status) && (
            <Card title={tr('Restore')}>
              <p className="muted">
                {tr('Status is now')} <strong>{tr(statusLabel(status))}</strong>{tr('. Restoring makes it active again right away: everyone can work, and closing or deletion is cancelled. Unpaid invoices stay open, so the billing timer can start again until they are paid.')}
              </p>
              <form action={restoreInstitution} className="stack">
                <input type="hidden" name="institution" value={inst.id} />
                <Tab value="danger" />
                <label>{tr('Reason')}<input name="reason" required minLength={3} maxLength={300} placeholder={tr('Paid by bank, Owner changed their mind…')} /></label>
                <button type="submit">{tr('Restore to active')}</button>
              </form>
            </Card>
          )}
          {(canSuspend(status) || status === 'suspended') && (
            <Card title={status === 'suspended' ? tr('Enable again') : tr('Suspend')} className="danger">
              <p className="muted">{status === 'suspended' ? tr('Everyone can sign in and work again.') : tr('Nobody can sign in until you enable it. Data stays.')}</p>
              <SuspendForm id={inst.id} suspended={status === 'suspended'} />
            </Card>
          )}
          {status !== 'deleted' && status !== 'deleting' && (
            <Card title={tr('Delete now')} className="danger">
              <p className="muted">
                {tr('Needs a second platform admin to approve on')} <a href="/console/deletions">{tr('Deletions')}</a> {tr('within 48 hours. Everything is deleted at once; offer the owner an export first.')}
              </p>
              <form action={requestDelete} className="stack">
                <input type="hidden" name="institution" value={inst.id} />
                <Tab value="danger" />
                <label>{tr('Type the name to confirm')}<input name="name_confirm" required placeholder={inst.name} autoComplete="off" /></label>
                <label>{tr('Reason')}<input name="reason" required minLength={10} maxLength={500} /></label>
                <button type="submit" className="danger">{tr('Ask to delete')}</button>
              </form>
            </Card>
          )}
        </div>
      )}
    </main>
  );
}
