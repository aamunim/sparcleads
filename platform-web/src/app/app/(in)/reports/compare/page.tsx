import Link from 'next/link';
import { Card, Empty, PageHeader } from '@/components/console/ui';
import { CompareForm } from '@/components/web/CompareForm';
import { CsvButton } from '@/components/web/CsvButton';
import { TrendChart } from '@/components/web/TrendChart';
import type { T } from '@/lib/consoleText';
import { serverSupabase } from '@/lib/supabase/server';
import {
  chosen, compareAsk, compareFrom, compareHref, hasRecords, METRICS, moved, pct, rankMove, readCompare, scaled, showNumber, unequal,
  type Compare, type CompareResult, type CompareRow, type CompareTrend, type View,
} from '@/lib/webCompare';
import { isId } from '@/lib/webLeads';
import { itemName, lookups, myBranches, worksIn } from '@/lib/webLookups';
import { todayIn } from '@/lib/webReports';
import { getWebLang, getWebT, webState } from '@/lib/webSession';

type Saved = { id: string; name: string; kind: string; config: unknown; shared: boolean; mine: boolean };
type Q = Record<string, string | string[] | undefined>;
const VIEWS: Record<View, string> = { total: 'Total', day: 'Per day', work: 'Per working day' };

// Comparing people and periods (§9.1, §4.8): the app's own report, with the same saved ones.
export default async function ComparePage({ searchParams }: { searchParams: Promise<Q> }) {
  const state = await webState();
  const supabase = await serverSupabase();
  if (state.kind !== 'in' || !supabase) return null; // the layout says why
  const [t, lang, raw] = await Promise.all([getWebT(), getWebLang(), searchParams]);
  const one = (k: string) => (typeof raw[k] === 'string' ? (raw[k] as string) : undefined);
  const crumbs = <Link href="/app/reports">{t('Reports')}</Link>;
  const { data: can, error: canError } = await supabase.rpc('can_compare');
  if (canError || can !== true) {
    return (
      <main><PageHeader crumbs={crumbs} title={t('Compare')} />
        {canError ? <p role="alert" className="error">{t(canError.message)}</p> : <Card><Empty title={t('You may not compare people.')} hint={t('An admin decides who may: Settings → Roles in the app.')} /></Card>}
      </main>
    );
  }
  const look = await lookups(state.member.institution_id);
  const today = todayIn(look.timeZone);
  const may = (p: string) => supabase.rpc('has_permission', { p_perm: p });
  const [saved, team, teams, branches, money, manage, shares, mine] = await Promise.all([
    supabase.rpc('saved_reports_list'), supabase.rpc('team_activity', { p_from: today, p_to: today }), supabase.rpc('teams_list'),
    supabase.from('branches').select('id,name,is_active').eq('institution_id', state.member.institution_id).order('name'),
    supabase.rpc('compare_money'), may('settings.manage'), may('reports.share'), myBranches(),
  ]);
  const reports = ((saved.data ?? []) as unknown as Saved[]).filter((r) => r.kind === 'compare');
  const id = one('report');
  const report = isId(id) ? reports.find((r) => r.id === id) ?? null : null;
  const c = one('c') !== undefined ? readCompare(one('c')) : compareFrom(report?.config);
  // Who does not see the team compares only their own two periods.
  const me = { id: state.boot.profile.id, name: state.boot.profile.full_name ?? t('You') };
  const seen = ((team.data as unknown as { people: { user_id: string; name: string }[] } | null)?.people ?? []).map((p) => ({ id: p.user_id, name: p.name }));
  const people = seen.some((p) => p.id === me.id) ? seen : [me, ...seen];
  const ask = compareAsk(c, today);
  const metric = one('m') && c.metrics.includes(one('m')!) ? one('m')! : c.metrics[0];
  const [answer, trend] = chosen(c)
    ? await Promise.all([supabase.rpc('compare_report', { p: ask as never }), supabase.rpc('compare_trend', { p: ask as never, p_metric: metric })])
    : [null, null];
  const r = (answer?.data ?? null) as unknown as CompareResult | null;
  const items = (list: { id: string; name: string; name_bn?: string | null; is_active: boolean }[], on?: string[]) => list.filter((x) => x.is_active || on?.includes(x.id)).map((x) => ({ id: x.id, name: itemName(x, lang) }));
  const view: View = one('v') && one('v')! in VIEWS ? (one('v') as View) : r && unequal(r) ? 'day' : 'total';
  return (
    <main className="wide">
      <PageHeader crumbs={crumbs} title={report?.name ?? t('Compare')} />
      {reports.length > 0 && (
        <nav className="filters" aria-label={t('Saved reports')}>
          {reports.map((x) => <Link key={x.id} className={`chip${x.id === report?.id ? ' on' : ''}`} aria-current={x.id === report?.id || undefined} title={x.mine ? undefined : t('Shared by somebody')} href={compareHref(compareFrom(x.config), x.id)}>{x.name}</Link>)}
        </nav>
      )}
      <CompareForm
        key={JSON.stringify([c, report])} first={c} report={report} people={people}
        teams={((teams.data as unknown as { teams: { id: string; name: string }[] } | null)?.teams ?? []).map((x) => ({ id: x.id, name: x.name }))}
        lists={{ course_ids: items(look.courses, c.filters.course_ids), source_ids: items(look.sources, c.filters.source_ids), branch_ids: items((branches.data ?? []).map((b) => ({ ...b, is_active: b.is_active && worksIn(mine, b.id) })), c.filters.branch_ids) }}
        money={money.data === true} share={manage.data === true || shares.data === true}
      />
      {!chosen(c) && <p className="muted">{t('Tick the people or groups to compare. One person can be compared with their own earlier time.')}</p>}
      {answer?.error && <p role="alert" className="error">{t(answer.error.message)}</p>}
      {r && <Answer r={r} c={c} report={report?.id ?? null} view={view} metric={metric} trend={(trend?.data ?? null) as unknown as CompareTrend | null} trendError={trend?.error ? t(trend.error.message) : null} t={t} bangla={lang === 'bn'} />}
    </main>
  );
}

function Answer({ r, c, report, view, metric, trend, trendError, t, bangla }: {
  r: CompareResult; c: Compare; report: string | null; view: View; metric: string; trend: CompareTrend | null; trendError: string | null; t: T; bangla: boolean;
}) {
  const day = (iso: string) => new Intl.DateTimeFormat(bangla ? 'bn-BD-u-nu-latn' : 'en-GB', { day: 'numeric', month: 'short', year: 'numeric', timeZone: 'UTC' }).format(new Date(`${iso}T00:00:00Z`));
  const info = (p: CompareResult['a']) => t('{0} – {1} ({2} days, {3} working)', day(p.from), day(p.to), p.days, p.work_days);
  const name = (m: string) => t(METRICS[m] ?? m);
  const less = (m: string) => r.lower.includes(m);
  const base = compareHref(c, report);
  const tone = (good: boolean | null) => (good === null ? 'muted' : good ? 'up' : 'down');
  const pair = (m: string, x: { a: CompareRow['a']; b: CompareRow['b'] }) => { const a = scaled(m, x.a?.[m], view, r.a); const b = scaled(m, x.b?.[m], view, r.b); return { a, b, ...moved(a, b, less(m)) }; };
  const total = { a: r.total.a, b: r.total.b };
  const records = (row: CompareRow, m: string) => `/app/reports/compare/records?${new URLSearchParams({ user: row.user_id!, metric: m, from: r.a.from, to: r.a.to, name: row.name, back: JSON.stringify(c), ...(report && { report }) })}`;
  const csv: unknown[][] = [
    [t('Name'), ...r.metrics.flatMap((m) => [`${name(m)} A`, `${name(m)} B`, `${name(m)} Δ`, `${name(m)} Δ%`])],
    ...[...r.rows, { name: t('Total'), ...total }].map((x) => [x.name, ...r.metrics.flatMap((m) => {
      const a = scaled(m, x.a?.[m], 'total', r.a); const b = scaled(m, x.b?.[m], 'total', r.b);
      return [a, b, a === null || b === null ? null : Math.round((a - b) * 100) / 100, pct(a, b)];
    })]),
  ];
  const buckets = trend && (trend.a.buckets.length >= trend.b.buckets.length ? trend.a.buckets : trend.b.buckets);
  // Minutes read better than seconds on an axis.
  const small = (v: number | null | undefined) => (v === null || v === undefined ? 0 : Math.round((['talk_sec', 'app_sec'].includes(metric) ? Number(v) / 60 : Number(v)) * 10) / 10);
  const movers = (list: { name: string; pct: number }[]) => list.map((x) => `${x.name} ${x.pct > 0 ? '+' : ''}${x.pct}%`).join(', ');
  return (
    <>
      <Card title={t('A against B')} actions={<CsvButton rows={csv} name={`compare-${r.a.from}-${r.b.from}.csv`} />}>
        <p className="muted" style={{ marginTop: 0 }}><b>A</b> {info(r.a)}<br /><b>B</b> {info(r.b)}</p>
        <nav className="filters" aria-label={t('How to show the numbers')}>
          {(Object.keys(VIEWS) as View[]).map((v) => <Link key={v} scroll={false} className={`chip${v === view ? ' on' : ''}`} aria-current={v === view || undefined} href={`${base}&m=${metric}&v=${v}`}>{t(VIEWS[v])}</Link>)}
        </nav>
        {unequal(r) && view !== 'total' && <p className="muted">{t('The two times are not equally long, so compare the numbers per day.')}</p>}
        {r.hidden > 0 && <p className="muted">{t('{0} people are left out, because you may not see their work.', r.hidden)}</p>}
        {r.unfiltered.length > 0 && <p className="muted">{t('The filters do not change these: {0}', r.unfiltered.map(name).join(', '))}</p>}
        <div className="table-wrap tall">
          <table className="compare">
            <thead>
              <tr><th rowSpan={2} scope="col">{t('Name')}</th>{r.metrics.map((m) => <th key={m} colSpan={3} scope="colgroup">{name(m)}</th>)}</tr>
              <tr>{r.metrics.flatMap((m) => ['A', 'B', 'Δ%'].map((h) => <th key={m + h} scope="col" className="num">{h}</th>))}</tr>
            </thead>
            <tbody>
              {r.rows.map((row) => (
                <tr key={row.id}>
                  <th scope="row">{row.name}<small className="muted">{row.kind === 'group' ? t('{0} people', row.members) : row.overall_a ? `#${row.overall_a} ${rankMove(row.overall_a, row.overall_b)}` : ''}</small></th>
                  {r.metrics.map((m) => {
                    const x = pair(m, row);
                    const under = row.kind === 'group' ? (row.avg_a?.[m] != null ? `⌀ ${showNumber(m, scaled(m, row.avg_a[m], view, r.a), t)}` : '') : row.rank_a?.[m] ? `#${row.rank_a[m]}` : '';
                    const text = showNumber(m, x.a, t);
                    return [
                      <td key={`${m}a`} className="num"><b>{row.user_id && hasRecords(m) && x.a !== null ? <Link href={records(row, m)} title={t('The records behind it')}>{text}</Link> : text}</b><small className="muted">{under}</small></td>,
                      <td key={`${m}b`} className="num muted">{showNumber(m, x.b, t)}</td>, <td key={`${m}c`} className={`num ${tone(x.good)}`}>{x.text}</td>,
                    ];
                  })}
                </tr>
              ))}
              <tr>
                <th scope="row">{t('Total')}</th>
                {r.metrics.map((m) => { const x = pair(m, total); return [<td key={`${m}a`} className="num"><b>{showNumber(m, x.a, t)}</b></td>, <td key={`${m}b`} className="num muted">{showNumber(m, x.b, t)}</td>, <td key={`${m}c`} className={`num ${tone(x.good)}`}>{x.text}</td>]; })}
              </tr>
            </tbody>
          </table>
        </div>
        <p className="muted">{t('# is the place in time A, with the places won or lost since time B. ⌀ is the average per person. Press a number to see the records behind it.')}</p>
        {r.up.length > 0 && <p style={{ margin: '4px 0' }}>{t('Most up in {0}: {1}', name(r.metrics[0]), movers(r.up))}</p>}
        {r.down.length > 0 && <p style={{ margin: '4px 0' }}>{t('Most down in {0}: {1}', name(r.metrics[0]), movers(r.down))}</p>}
      </Card>
      <Card title={trend?.step === 7 ? t('Week by week') : t('Day by day')}>
        <nav className="filters" aria-label={t('Activities')}>
          {r.metrics.map((m) => <Link key={m} scroll={false} className={`chip${m === metric ? ' on' : ''}`} aria-current={m === metric || undefined} href={`${base}&v=${view}&m=${m}`}>{name(m)}</Link>)}
        </nav>
        {trendError && <p role="alert" className="error">{trendError}</p>}
        {trend && buckets && (
          <TrendChart
            title={name(metric)} names={[t('Time A'), t('Time B')]}
            days={buckets.map((_, i) => ({ label: [trend.a.buckets[i], trend.b.buckets[i]].map((d) => (d ? day(d) : '—')).join(' / '), a: small(trend.total.a?.[i]), b: small(trend.total.b?.[i]) }))}
          />
        )}
        {trend?.more && <p className="muted">{t('Only the first 20 people are in this chart.')}</p>}
      </Card>
    </>
  );
}
