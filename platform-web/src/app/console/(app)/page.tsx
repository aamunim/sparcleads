import Link from 'next/link';
import { LIST_SORTS, dhakaTime, institutionListArgs, meterText, statusLabel, type InstitutionRow } from '@/lib/console';
import { INSTITUTION_VIEWS, currentView, initials } from '@/lib/consoleUi';
import { serverSupabase } from '@/lib/supabase/server';
import { Icon } from '@/components/console/Icon';
import { SelectAll } from '@/components/console/SelectAll';
import { Empty, Health, PageHeader, StatusPill, Tabs } from '@/components/console/ui';
import { bulkExtendTrial } from './institutions/actions';
import { getT } from '@/lib/consoleLang';

type Q = Record<string, string | undefined>;
type Props = { searchParams: Promise<Q> };

const STATUSES = ['trial', 'active', 'past_due', 'grace', 'read_only', 'suspended', 'pending_deletion', 'closing'];
const TYPES = ['kg', 'primary', 'high_school', 'college', 'polytechnic', 'university', 'coaching'];
const SORT_LABEL: Record<string, string> = { created: 'Created', name: 'Name', status: 'Status', health: 'Health', last_activity: 'Last activity' };

// Institutions list (§8.4.3, D222): saved views, filters, sorting, 50 a page, bulk extend trial and CSV export.
export default async function InstitutionsPage({ searchParams }: Props) {
  const t = await getT();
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
    q.status ? { key: 'status', label: t(statusLabel(q.status)) } : null,
    q.plan ? { key: 'plan', label: plans.find((p) => p.key === q.plan)?.name_en ?? q.plan } : null,
    q.type ? { key: 'type', label: t(q.type) } : null,
    q.trial === '1' ? { key: 'trial', label: t('Trial ends in 7 days') } : null,
    q.web === '1' ? { key: 'web', label: t('Web add-on') } : null,
    q.health ? { key: 'health', label: t('Health < {0}', q.health) } : null,
    q.from ? { key: 'from', label: t('From {0}', q.from) } : null,
    q.to ? { key: 'to', label: t('To {0}', q.to) } : null,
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
        title={t('Institutions')}
        subtitle={t('{0} matching{1}', res.total.toLocaleString('en-IN'), view === 'all' ? '' : t(' this view'))}
        actions={
          <>
            <a className="btn secondary" href={`/console/institutions/csv?${new URLSearchParams(keep).toString()}`}>{t('Export CSV')}</a>
            <Link className="btn" href="/console/new"><Icon name="plus" size={16} /> {t('New institution')}</Link>
          </>
        }
      />

      <Tabs label={t('Saved views')} active={view}
        items={INSTITUTION_VIEWS.map((v) => ({ key: v.key, label: t(v.label), href: `/console?${new URLSearchParams(v.query).toString()}` }))} />

      <form className="filters" role="search">
        <label className="search-field">
          <span className="sr-only">{t('Search')}</span>
          <Icon name="search" size={16} />
          <input name="q" defaultValue={q.q} placeholder={t('Name, short id, owner email or phone')} type="search" />
        </label>
        <select name="status" defaultValue={q.status ?? ''} aria-label={t('Status')}>
          <option value="">{t('Any status')}</option>
          {STATUSES.map((s) => <option key={s} value={s}>{t(statusLabel(s))}</option>)}
        </select>
        <select name="plan" defaultValue={q.plan ?? ''} aria-label={t('Plan')}>
          <option value="">{t('Any plan')}</option>
          {plans.map((p) => <option key={p.key} value={p.key}>{p.name_en}</option>)}
        </select>
        <select name="sort" defaultValue={q.sort ?? 'created'} aria-label={t('Sort')}>
          {LIST_SORTS.map((s) => <option key={s} value={s}>{t('Sort:')} {t(SORT_LABEL[s] ?? s)}</option>)}
        </select>
        {q.desc === '1' && <input type="hidden" name="desc" value="1" />}
        <label className="check"><input type="checkbox" name="trial" value="1" defaultChecked={q.trial === '1'} /> {t('Trial ends in 7 days')}</label>
        <button type="submit">{t('Show')}</button>
        <details open={moreOpen} style={{ flexBasis: '100%' }}>
          <summary>{t('More filters')}</summary>
          <div className="row">
            <select name="type" defaultValue={q.type ?? ''} aria-label={t('Type')}>
              <option value="">{t('Any type')}</option>
              {TYPES.map((x) => <option key={x} value={x}>{t(x)}</option>)}
            </select>
            <label>{t('Created from')}<input type="date" name="from" defaultValue={q.from} /></label>
            <label>{t('to')}<input type="date" name="to" defaultValue={q.to} /></label>
            <label>{t('Health below')}<input type="number" name="health" min={1} max={100} defaultValue={q.health} style={{ width: 90 }} /></label>
            <label className="check"><input type="checkbox" name="web" value="1" defaultChecked={q.web === '1'} /> {t('Web add-on')}</label>
          </div>
        </details>
      </form>

      {active.length > 0 && (
        <div className="filters">
          {active.map((a) => (
            <a key={a.key} className="chip on" href={without(a.key)} aria-label={t('Remove filter {0}', a.label)}>{a.label} <Icon name="close" size={12} /></a>
          ))}
          <a href="/console" className="muted">{t('Clear all')}</a>
        </div>
      )}

      {error && <p role="alert" className="error">{t(error.message)} <a href={href({})}>{t('Retry')}</a></p>}
      {!error && res.rows.length === 0 && (
        <div className="card"><Empty title={t('No institutions here')} hint={active.length ? t('Try removing a filter.') : t('Create the first one.')}
          action={active.length ? <a className="btn secondary" href="/console">{t('Clear filters')}</a> : <Link className="btn" href="/console/new">{t('New institution')}</Link>} /></div>
      )}
      {res.rows.length > 0 && (
        <form action={bulkExtendTrial} className="selectable" style={{ display: 'flex', flexDirection: 'column', gap: 12 }}>
          <div className="table-wrap">
            <table>
              <thead>
                <tr>
                  <th style={{ width: 36 }}><SelectAll label={t('Select every row on this page')} /></th>
                  <th><a href={sortHref('name')}>{t('Institution')}{sortMark('name')}</a></th>
                  <th><a href={sortHref('status')}>{t('Status')}{sortMark('status')}</a></th>
                  <th>{t('Plan')}</th>
                  <th><a href={sortHref('health')}>{t('Health')}{sortMark('health')}</a></th>
                  <th>{t('Owner')}</th>
                  <th className="num">{t('Members')}</th>
                  <th className="num">{t('Open leads')}</th>
                  <th className="num">{t('SMS / AI (month)')}</th>
                  <th><a href={sortHref('last_activity')}>{t('Last active')}{sortMark('last_activity')}</a></th>
                  <th><a href={sortHref('created')}>{t('Created')}{sortMark('created')}</a></th>
                </tr>
              </thead>
              <tbody>
                {res.rows.map((r) => (
                  <tr key={r.id}>
                    <td><input type="checkbox" name="id" value={r.id} aria-label={t('Select {0}', r.name)} /></td>
                    <td>
                      <Link href={`/console/institutions/${r.id}`} style={{ display: 'flex', alignItems: 'center', gap: 10, color: 'inherit' }}>
                        <span className="initials">{initials(r.name)}</span>
                        <span style={{ minWidth: 0 }}>
                          <span style={{ display: 'block', fontWeight: 600 }}>{r.name}</span>
                          <span className="muted">{r.short_id}{r.types.length ? ` · ${r.types.map((x) => t(x)).join(', ')}` : ''}</span>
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
                    <td className="muted" style={{ whiteSpace: 'nowrap' }}>{dhakaTime(r.last_activity) || t('never')}</td>
                    <td className="muted" style={{ whiteSpace: 'nowrap' }}>{new Date(r.created_at).toLocaleDateString('en-GB', { timeZone: 'Asia/Dhaka' })}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
          <div className="row" style={{ alignItems: 'center' }}>
            <span className="muted">{t('Page')} {res.page} {t('of')} {pages} · {res.total} {t('institution(s)')}</span>
            <span style={{ flex: 1 }} />
            {res.page > 1 && <a className="btn secondary small" href={href({ page: String(res.page - 1) })}>{t('← Previous')}</a>}
            {res.page < pages && <a className="btn secondary small" href={href({ page: String(res.page + 1) })}>{t('Next →')}</a>}
          </div>
          <div className="bulk" role="region" aria-label={t('Selected institutions')}>
            <span className="picked" />
            <label>{t('Extend trial by')}<input type="number" name="days" min={1} max={90} defaultValue={7} required style={{ width: 70 }} /> {t('days')}</label>
            <input name="reason" required minLength={3} placeholder={t('Reason')} aria-label={t('Reason')} />
            <button type="submit">{t('Extend trial')}</button>
          </div>
        </form>
      )}
    </main>
  );
}
