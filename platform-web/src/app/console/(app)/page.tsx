import Link from 'next/link';
import { LIST_SORTS, dhakaTime, institutionListArgs, meterText, statusLabel, type InstitutionRow } from '@/lib/console';
import { INSTITUTION_VIEWS, currentView, initials } from '@/lib/consoleUi';
import { serverSupabase } from '@/lib/supabase/server';
import { Icon } from '@/components/console/Icon';
import { SelectAll } from '@/components/console/SelectAll';
import { Empty, Health, PageHeader, StatusPill, Tabs } from '@/components/console/ui';
import { bulkExtendTrial } from './institutions/actions';

type Q = Record<string, string | undefined>;
type Props = { searchParams: Promise<Q> };

const STATUSES = ['trial', 'active', 'past_due', 'grace', 'read_only', 'suspended', 'pending_deletion', 'closing'];
const TYPES = ['kg', 'primary', 'high_school', 'college', 'polytechnic', 'university', 'coaching'];
const SORT_LABEL: Record<string, string> = { created: 'Created', name: 'Name', status: 'Status', health: 'Health', last_activity: 'Last activity' };

// Institutions list (§8.4.3, D222): saved views, filters, sorting, 50 a page, bulk extend trial and CSV export.
export default async function InstitutionsPage({ searchParams }: Props) {
  const q = await searchParams;
  const supabase = await serverSupabase();
  const args = institutionListArgs(q);
  const [{ data, error }, { data: pl }] = await Promise.all([
    supabase!.rpc('platform_institutions_list', { p: args as never }),
    supabase!.rpc('platform_plans'),
  ]);
  const res = (data ?? { rows: [], total: 0, page: 1, size: 50 }) as { rows: InstitutionRow[]; total: number; page: number; size: number };
  const plans = (pl ?? []) as unknown as { key: string; name_en: string }[];
  const keep = Object.fromEntries(Object.entries(q).filter(([k, v]) => v && k !== 'page' && k !== 'msg')) as Record<string, string>;
  const href = (extra: Record<string, string>) => `/console?${new URLSearchParams({ ...keep, ...extra }).toString()}`;
  const pages = Math.max(1, Math.ceil(res.total / res.size));
  const view = currentView(q);
  const moreOpen = Boolean(q.type || q.from || q.to || q.web || q.health);
  const active: { key: string; label: string }[] = [
    q.q ? { key: 'q', label: `“${q.q}”` } : null,
    q.status ? { key: 'status', label: statusLabel(q.status) } : null,
    q.plan ? { key: 'plan', label: plans.find((p) => p.key === q.plan)?.name_en ?? q.plan } : null,
    q.type ? { key: 'type', label: q.type.replace('_', ' ') } : null,
    q.trial === '1' ? { key: 'trial', label: 'Trial ends in 7 days' } : null,
    q.web === '1' ? { key: 'web', label: 'Web add-on' } : null,
    q.health ? { key: 'health', label: `Health < ${q.health}` } : null,
    q.from ? { key: 'from', label: `From ${q.from}` } : null,
    q.to ? { key: 'to', label: `To ${q.to}` } : null,
  ].filter((x): x is { key: string; label: string } => x !== null);
  const without = (key: string) => {
    const next = { ...keep };
    delete next[key];
    return `/console?${new URLSearchParams(next).toString()}`;
  };
  const sortHref = (key: string) => href({ sort: key, desc: q.sort === key && q.desc !== '1' ? '1' : '' });
  const sortMark = (key: string) => ((q.sort ?? 'created') === key ? (q.desc === '1' ? ' ↓' : ' ↑') : '');

  return (
    <main>
      <PageHeader
        title="Institutions"
        subtitle={`${res.total.toLocaleString('en-IN')} matching${view === 'all' ? '' : ' this view'}`}
        actions={
          <>
            <a className="btn secondary" href={`/console/institutions/csv?${new URLSearchParams(keep).toString()}`}>Export CSV</a>
            <Link className="btn" href="/console/new"><Icon name="plus" size={16} /> New institution</Link>
          </>
        }
      />

      <Tabs label="Saved views" active={view}
        items={INSTITUTION_VIEWS.map((v) => ({ key: v.key, label: v.label, href: `/console?${new URLSearchParams(v.query).toString()}` }))} />

      <form className="filters" role="search">
        <label className="search-field">
          <span className="sr-only">Search</span>
          <Icon name="search" size={16} />
          <input name="q" defaultValue={q.q} placeholder="Name, short id, owner email or phone" type="search" />
        </label>
        <select name="status" defaultValue={q.status ?? ''} aria-label="Status">
          <option value="">Any status</option>
          {STATUSES.map((s) => <option key={s} value={s}>{statusLabel(s)}</option>)}
        </select>
        <select name="plan" defaultValue={q.plan ?? ''} aria-label="Plan">
          <option value="">Any plan</option>
          {plans.map((p) => <option key={p.key} value={p.key}>{p.name_en}</option>)}
        </select>
        <select name="sort" defaultValue={q.sort ?? 'created'} aria-label="Sort">
          {LIST_SORTS.map((s) => <option key={s} value={s}>Sort: {SORT_LABEL[s] ?? s}</option>)}
        </select>
        {q.desc === '1' && <input type="hidden" name="desc" value="1" />}
        <label className="check"><input type="checkbox" name="trial" value="1" defaultChecked={q.trial === '1'} /> Trial ends in 7 days</label>
        <button type="submit">Show</button>
        <details open={moreOpen} style={{ flexBasis: '100%' }}>
          <summary>More filters</summary>
          <div className="row">
            <select name="type" defaultValue={q.type ?? ''} aria-label="Type">
              <option value="">Any type</option>
              {TYPES.map((t) => <option key={t} value={t}>{t.replace('_', ' ')}</option>)}
            </select>
            <label>Created from<input type="date" name="from" defaultValue={q.from} /></label>
            <label>to<input type="date" name="to" defaultValue={q.to} /></label>
            <label>Health below<input type="number" name="health" min={1} max={100} defaultValue={q.health} style={{ width: 90 }} /></label>
            <label className="check"><input type="checkbox" name="web" value="1" defaultChecked={q.web === '1'} /> Web add-on</label>
          </div>
        </details>
      </form>

      {active.length > 0 && (
        <div className="filters">
          {active.map((a) => (
            <a key={a.key} className="chip on" href={without(a.key)} aria-label={`Remove filter ${a.label}`}>{a.label} <Icon name="close" size={12} /></a>
          ))}
          <a href="/console" className="muted">Clear all</a>
        </div>
      )}

      {error && <p role="alert" className="error">{error.message} <a href={href({})}>Retry</a></p>}
      {!error && res.rows.length === 0 && (
        <div className="card"><Empty title="No institutions here" hint={active.length ? 'Try removing a filter.' : 'Create the first one.'}
          action={active.length ? <a className="btn secondary" href="/console">Clear filters</a> : <Link className="btn" href="/console/new">New institution</Link>} /></div>
      )}
      {res.rows.length > 0 && (
        <form action={bulkExtendTrial} className="selectable" style={{ display: 'flex', flexDirection: 'column', gap: 12 }}>
          <div className="table-wrap">
            <table>
              <thead>
                <tr>
                  <th style={{ width: 36 }}><SelectAll label="Select every row on this page" /></th>
                  <th><a href={sortHref('name')}>Institution{sortMark('name')}</a></th>
                  <th><a href={sortHref('status')}>Status{sortMark('status')}</a></th>
                  <th>Plan</th>
                  <th><a href={sortHref('health')}>Health{sortMark('health')}</a></th>
                  <th>Owner</th>
                  <th className="num">Members</th>
                  <th className="num">Open leads</th>
                  <th className="num">SMS / AI (month)</th>
                  <th><a href={sortHref('last_activity')}>Last active{sortMark('last_activity')}</a></th>
                  <th><a href={sortHref('created')}>Created{sortMark('created')}</a></th>
                </tr>
              </thead>
              <tbody>
                {res.rows.map((r) => (
                  <tr key={r.id}>
                    <td><input type="checkbox" name="id" value={r.id} aria-label={`Select ${r.name}`} /></td>
                    <td>
                      <Link href={`/console/institutions/${r.id}`} style={{ display: 'flex', alignItems: 'center', gap: 10, color: 'inherit' }}>
                        <span className="initials">{initials(r.name)}</span>
                        <span style={{ minWidth: 0 }}>
                          <span style={{ display: 'block', fontWeight: 600 }}>{r.name}</span>
                          <span className="muted">{r.short_id}{r.types.length ? ` · ${r.types.join(', ')}` : ''}</span>
                        </span>
                      </Link>
                    </td>
                    <td><StatusPill status={r.status} /></td>
                    <td>{r.plan?.name ?? <span className="muted">—</span>}</td>
                    <td><Health value={r.health} /></td>
                    <td className="muted" style={{ maxWidth: 200, overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap' }}>{r.owner ?? '—'}</td>
                    <td className="num">{meterText(r.members)}</td>
                    <td className="num">{meterText(r.open_leads)}</td>
                    <td className="num">{r.sms_month} / {r.ai_month}</td>
                    <td className="muted" style={{ whiteSpace: 'nowrap' }}>{dhakaTime(r.last_activity) || 'never'}</td>
                    <td className="muted" style={{ whiteSpace: 'nowrap' }}>{new Date(r.created_at).toLocaleDateString('en-GB', { timeZone: 'Asia/Dhaka' })}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
          <div className="row" style={{ alignItems: 'center' }}>
            <span className="muted">Page {res.page} of {pages} · {res.total} institution(s)</span>
            <span style={{ flex: 1 }} />
            {res.page > 1 && <a className="btn secondary small" href={href({ page: String(res.page - 1) })}>← Previous</a>}
            {res.page < pages && <a className="btn secondary small" href={href({ page: String(res.page + 1) })}>Next →</a>}
          </div>
          <div className="bulk" role="region" aria-label="Selected institutions">
            <span className="picked" />
            <label>Extend trial by<input type="number" name="days" min={1} max={90} defaultValue={7} required style={{ width: 70 }} /> days</label>
            <input name="reason" required minLength={3} placeholder="Reason" aria-label="Reason" />
            <button type="submit">Extend trial</button>
          </div>
        </form>
      )}
    </main>
  );
}
