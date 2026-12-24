import Link from 'next/link';
import { Card, Empty, PageHeader } from '@/components/console/ui';
import { BuilderForm, type Lists } from '@/components/web/BuilderForm';
import { CsvButton } from '@/components/web/CsvButton';
import { serverSupabase } from '@/lib/supabase/server';
import { builderHref, builderPeriod, configFrom, dims, gridOf, keyName, measures, readConfig, show, TIME_DIMS, type OwnDim, type Result, type Row } from '@/lib/webBuilder';
import { isId } from '@/lib/webLeads';
import { itemName, lookups, worksIn } from '@/lib/webLookups';
import { todayIn } from '@/lib/webReports';
import { getWebLang, getWebT, webState } from '@/lib/webSession';

type Saved = { id: string; name: string; kind: string; config: unknown; shared: boolean; mine: boolean };
type Structure = { settings: { use_departments?: boolean } | null; branches: { id: string; name: string; active: boolean }[]; departments: { id: string; name: string; active: boolean; branch_id: string | null }[]; mine?: string[] | null };

// The Report Builder (§9.1, §4.7): the app's own, with the same saved reports.
export default async function Builder({ searchParams }: { searchParams: Promise<{ c?: string | string[]; report?: string | string[] }> }) {
  const state = await webState();
  const supabase = await serverSupabase();
  if (state.kind !== 'in' || !supabase) return null; // the layout says why
  const [t, lang, q] = await Promise.all([getWebT(), getWebLang(), searchParams]);
  const crumbs = <Link href="/app/reports">{t('Reports')}</Link>;
  if (!state.reports) return <main><PageHeader crumbs={crumbs} title={t('Report builder')} /><Card><Empty title={t('Reports are not open for you')} hint={t('An admin decides who sees them: Settings → Reports in the app.')} /></Card></main>;
  const may = (p: string) => supabase.rpc('has_permission', { p_perm: p });
  const [saved, fields, structure, look, manage, pays, shares, events] = await Promise.all([
    supabase.rpc('saved_reports_list'), supabase.rpc('builder_fields'), supabase.rpc('structure_get'), lookups(state.member.institution_id),
    may('settings.manage'), may('payments.manage'), may('reports.share'),
    supabase.rpc('events_list', { p_tab: 'all' }), // an error when events are off or not for this person: then there is no such filter
  ]);
  const reports = ((saved.data ?? []) as unknown as Saved[]).filter((r) => r.kind === 'builder');
  const report = typeof q.report === 'string' && isId(q.report) ? reports.find((r) => r.id === q.report) ?? null : null;
  const c = typeof q.c === 'string' ? readConfig(q.c) : configFrom(report?.config);
  const own = (fields.data ?? []) as unknown as OwnDim[];
  const s = structure.data as unknown as Structure | null;
  const departments = s?.settings?.use_departments === true;
  const { data, error } = await supabase.rpc('builder_report', { p: { ...c, ...builderPeriod(c.period, todayIn(look.timeZone)) } as never });
  const r = data as unknown as Result | null;
  const items = (list: { id: string; name: string; name_bn?: string | null; is_active: boolean }[], on?: string[]) => list.filter((x) => x.is_active || on?.includes(x.id)).map((x) => ({ id: x.id, name: itemName(x, lang) }));
  const branchOf = (x: { id: string; branch_id?: string | null }) => ('branch_id' in x ? x.branch_id : x.id);
  const plain = (list: Structure['branches'] | undefined, on?: string[]) => (list ?? []).filter((x) => (x.active && worksIn(s?.mine ?? null, branchOf(x))) || on?.includes(x.id)).map((x) => ({ id: x.id, name: x.name }));
  const met = ((events.data ?? []) as unknown as { id: string; name: string; start_at: string }[]).toSorted((a, b) => b.start_at.localeCompare(a.start_at)).map((e) => ({ id: e.id, name: e.name }));
  const lists: Lists = {
    course_ids: items(look.courses, c.filters.course_ids), source_ids: items(look.sources, c.filters.source_ids), stage_ids: items(look.stages, c.filters.stage_ids),
    branch_ids: plain(s?.branches, c.filters.branch_ids), department_ids: departments ? plain(s?.departments, c.filters.department_ids) : [],
    event_ids: [...met, ...(c.filters.event_ids ?? []).filter((id) => !met.some((e) => e.id === id)).map((id) => ({ id, name: t('An event you cannot see') }))],
  };
  return (
    <main className="wide">
      <PageHeader crumbs={crumbs} title={report?.name ?? t('Report builder')} />
      {reports.length > 0 && (
        <nav className="filters" aria-label={t('Saved reports')}>
          {reports.map((x) => <Link key={x.id} className={`chip${x.id === report?.id ? ' on' : ''}`} aria-current={x.id === report?.id || undefined} title={x.mine ? undefined : t('Shared by somebody')} href={builderHref(configFrom(x.config), x.id)}>{x.name}</Link>)}
        </nav>
      )}
      <BuilderForm key={JSON.stringify([c, report])} first={c} report={report} own={own} lists={lists} departments={departments} money={manage.data === true || pays.data === true} share={manage.data === true || shares.data === true} />
      {error && <p role="alert" className="error">{t(error.message)}</p>}
      {r && <Answer r={r} own={own} t={t} bangla={lang === 'bn'} title={report?.name} />}
      {report && <p className="muted">{t('Scheduled sending of a saved report is set in the app.')}</p>}
    </main>
  );
}

function Answer({ r, own, t, bangla, title }: { r: Result; own: OwnDim[]; t: Awaited<ReturnType<typeof getWebT>>; bangla: boolean; title?: string }) {
  const [d1, d2] = r.group_by;
  const all = dims(r.source, own, true, bangla);
  const dimName = (d: string) => { const x = all.find((y) => y.key === d); return x ? (x.own ? x.label : t(x.label)) : d; };
  const measure = t(measures(r.source).find((m) => m.key === r.measure)?.label ?? r.measure);
  const one = (x: Row) => keyName(r.source, d1, x.k1, x.l1, t, bangla);
  const two = (x: Row) => keyName(r.source, d2, x.k2, x.l2, t, bangla);
  const val = (v: number | null) => show(v, r.source, r.measure);
  const most = Math.max(1e-9, ...r.rows.flatMap((x) => [Number(x.v) || 0, Number(x.pv) || 0]));
  const width = (v: number | null) => `${Math.max(0, ((Number(v) || 0) * 100) / most)}%`;
  const many = own.find((f) => f.type === 'multi_select' && r.group_by.includes(f.dim));
  const grid = d2 ? gridOf(r.rows) : null;
  const names = new Map(r.rows.flatMap((x) => (d2 ? [[`1${x.k1 ?? ''}`, one(x)], [`2${x.k2 ?? ''}`, two(x)]] : [])) as [string, string][]);
  if (grid) for (const [i, d] of [d1, d2].entries()) if (TIME_DIMS.includes(d)) (i ? grid.cols : grid.rows).sort();
  const day = (iso: string) => new Intl.DateTimeFormat(bangla ? 'bn-BD-u-nu-latn' : 'en-GB', { day: 'numeric', month: 'short', year: 'numeric', timeZone: 'UTC' }).format(new Date(`${iso}T00:00:00Z`));
  const csv: unknown[][] = [
    [...(d1 ? [dimName(d1)] : []), ...(d2 ? [dimName(d2)] : []), measure, t('Records'), ...(r.prev_year ? [`${measure} · ${t('A year before')}`, `${t('Records')} · ${t('A year before')}`] : [])],
    ...r.rows.map((x) => [one(x), ...(d2 ? [two(x)] : []), x.v, x.n, ...(r.prev_year ? [x.pv, x.pn ?? 0] : [])]),
    [...(d1 ? [t('Total')] : []), ...(d2 ? [''] : []), r.total.v, r.total.n, ...(r.prev_year ? [r.total.pv, r.total.pn] : [])],
  ];
  const list = (
    <div className="table-wrap tall">
      <table>
        <thead>
          <tr><th>{dimName(d1)}</th>{d2 && <th>{dimName(d2)}</th>}<th className="num">{measure}</th><th aria-hidden="true" /><th className="num">{t('Records')}</th>{r.prev_year && <th className="num">{t('A year before')}</th>}</tr>
        </thead>
        <tbody>
          {r.rows.map((x) => (
            <tr key={`${x.k1}|${x.k2}`}>
              <td>{one(x)}</td>{d2 && <td>{two(x)}</td>}<td className="num"><b>{val(x.v)}</b></td>
              <td className="bar-cell" aria-hidden="true"><span style={{ width: width(x.v) }} />{r.prev_year && <span className="old" style={{ width: width(x.pv) }} />}</td>
              <td className="num">{x.n}</td>{r.prev_year && <td className="num">{val(x.pv)}</td>}
            </tr>
          ))}
        </tbody>
      </table>
    </div>
  );
  return (
    <Card title={`${measure}: ${val(r.total.v ?? (r.measure === 'count' ? 0 : null))}`} actions={r.total.n > 0 && <CsvButton rows={csv} name={`report-${r.source}-${r.from}.csv`} />}>
      <p className="muted" style={{ marginTop: 0 }}>
        {title && `${title} · `}{day(r.from)} – {day(r.to)} · {t('{0} records', r.total.n)}
        {r.prev_year && ` · ${t('A year before: {0} ({1} records)', val(r.total.pv), r.total.pn ?? 0)}`}
      </p>
      {!r.rows.length && d1 && <p className="muted">{t('Nothing in this time.')}</p>}
      {many && <p className="muted">{t('A record can have several choices of {0} and then counts in several rows. The total counts it once.', dimName(many.dim))}</p>}
      {grid && r.rows.length > 0 && (
        <>
          <div className="table-wrap tall">
            <table className="grid2">
              <thead><tr><th>{dimName(d1)}</th>{grid.cols.map((k) => <th key={k} scope="col" className="num">{names.get(`2${k}`)}</th>)}</tr></thead>
              <tbody>
                {grid.rows.map((a) => (
                  <tr key={a}>
                    <th scope="row">{names.get(`1${a}`)}</th>
                    {grid.cols.map((b) => {
                      const x = grid.at.get(`${a}|${b}`);
                      return <td key={b} style={x?.v ? { background: `color-mix(in srgb, var(--c-chart-1) ${6 + Math.round((Number(x.v) * 34) / most)}%, transparent)` } : undefined}>{x ? val(x.v) : ''}</td>;
                    })}
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
          <details><summary>{t('As a list')}</summary>{list}</details>
        </>
      )}
      {!grid && d1 && r.rows.length > 0 && list}
      {r.truncated && <p className="muted">{t('Only the first 500 rows are shown.')}</p>}
    </Card>
  );
}
