import Link from 'next/link';
import type { ReactNode } from 'react';
import { Card, Empty, Kpi, PageHeader } from '@/components/console/ui';
import { CsvButton } from '@/components/web/CsvButton';
import { ReportFilters } from '@/components/web/ReportFilters';
import { TrendChart } from '@/components/web/TrendChart';
import { taka } from '@/lib/consoleUi';
import { serverSupabase } from '@/lib/supabase/server';
import { hoursMinutes } from '@/lib/web';
import { isId, type Query } from '@/lib/webLeads';
import { itemName, lookups } from '@/lib/webLookups';
import { change, heatHours, percent, periodOf, PERIODS, reportsHref, todayIn, trendFrom, WEEK, type HeatCell, type Report, type Trend, type WaCount, type WaReport, WA_SOURCES, waCsv } from '@/lib/webReports';
import { getWebLang, getWebT, webState } from '@/lib/webSession';

type Cfg = { can_see: boolean; team: boolean; money: boolean; parts: Record<string, boolean> };

function Bars({ rows }: { rows: { name: string; value: number; extra?: string }[] }) {
  const max = Math.max(1, ...rows.map((r) => r.value));
  return (
    <ul className="hbars">
      {rows.map((r, i) => (
        <li key={i} title={`${r.name}: ${r.value}${r.extra ? ` · ${r.extra}` : ''}`}>
          <span className="name">{r.name}</span><span className="track"><span style={{ width: `${(r.value * 100) / max}%` }} /></span>
          <b>{r.value}</b>{r.extra !== undefined && <span className="muted extra">{r.extra}</span>}
        </li>
      ))}
    </ul>
  );
}

// Reports (§9.1 10.4, §4.2): the same numbers as in the app, for whoever may see them there.
export default async function WebReports({ searchParams }: { searchParams: Promise<Record<string, string | string[] | undefined>> }) {
  const state = await webState();
  const supabase = await serverSupabase();
  if (state.kind !== 'in' || !supabase) return null; // the layout says why
  const t = await getWebT();
  const lang = await getWebLang();
  const [{ data: c }, look] = await Promise.all([supabase.rpc('reports_cfg'), lookups(state.member.institution_id)]);
  const cfg = c as unknown as Cfg | null;
  if (!cfg?.can_see) return <main><Card><Empty title={t('Reports are not open for you')} hint={t('An admin decides who sees them: Settings → Reports in the app.')} /></Card></main>;
  const q: Query = Object.fromEntries(Object.entries(await searchParams).map(([k, v]) => [k, Array.isArray(v) ? v[0] : v]));
  const today = todayIn(look.timeZone);
  const { key, from, to } = periodOf(q, today);
  const person = cfg.team && isId(q.person) ? q.person : null;
  const course = isId(q.course) ? q.course : null;
  const part = (k: string) => cfg.parts[k] !== false;
  // Day by day and the hours are not kept per course, so they step aside when one is chosen.
  const [{ data: rep, error }, trendGot, heatGot, waGot] = await Promise.all([
    supabase.rpc('lead_report', { p_from: from, p_to: to, p_user: person as never, p_course: course as never }),
    course ? null : supabase.rpc('dashboard_trend', { p_from: trendFrom(from, to), p_to: to, p_user: person as never }),
    course || !part('heatmap') ? null : supabase.rpc('call_heatmap', { p_from: from, p_to: to, p_user: person as never }),
    course ? null : supabase.rpc('wa_opens_report', { p_from: from, p_to: to, p_user: person as never }),
  ]);
  const r = rep as unknown as Report | null;
  const trend = (trendGot?.data ?? null) as unknown as Trend | null;
  const heat = (heatGot?.data ?? []) as unknown as HeatCell[];
  const wa = (waGot?.data ?? null) as unknown as WaReport | null;
  const problem = error ?? trendGot?.error ?? heatGot?.error ?? waGot?.error;
  const day = (iso: string) => new Intl.DateTimeFormat(lang === 'bn' ? 'bn-BD-u-nu-latn' : 'en-GB', { day: 'numeric', month: 'short', timeZone: 'UTC' }).format(new Date(`${iso}T00:00:00Z`));
  const named = (x: { name: string; name_bn?: string | null }) => (lang === 'bn' && x.name_bn) || (x.name === '—' ? x.name : ['No source', 'No reason', 'Web form'].includes(x.name) ? t(x.name) : x.name);
  const time = (sec: number) => { const [h, m] = hoursMinutes(sec); return h ? t('{0} h {1} min', h, m) : t('{0} min', m); };
  // Compared only when the days shown are the whole period.
  const whole = trend && trendFrom(from, to) === from;
  const against = (now: number, before: number | null | undefined): { sub?: ReactNode; subTone?: 'up' | 'down' | 'flat' } => {
    if (!whole) return {};
    const p = change(now, before ?? 0);
    if (p === null) return { sub: t('Nothing before to compare'), subTone: 'flat' };
    return { sub: `${p > 0 ? '▲' : p < 0 ? '▼' : '='} ${Math.abs(p)}% ${t('than the time before')}`, subTone: p > 0 ? 'up' : p < 0 ? 'down' : 'flat' };
  };
  const pct = (a: number, b: number) => { const p = percent(a, b); return p === null ? '—' : `${p}%`; };
  const s = r?.summary;
  const waBar = (x: WaCount, name: string) => ({ name, value: x.opens, extra: t('{0} done', x.sent + x.called) });
  const none = <p className="muted">{t('Nothing in this time.')}</p>;
  const hours = heatHours(heat);
  const cell = new Map(heat.map((h) => [`${h.dow}-${h.hour}`, h]));
  return (
    <main className="wide">
      <PageHeader title={t('Reports')} subtitle={`${day(from)} – ${day(to)} · ${r?.team_view ? t('The leads you may see') : t('Your own leads')}`} actions={<><Link className="btn secondary" href="/app/reports/builder">{t('Report builder')}</Link><Link className="btn secondary" href="/app/reports/compare">{t('Compare')}</Link></>} />
      <nav className="filters" aria-label={t('Period')}>
        {PERIODS.map((p) => (
          <Link key={p.key} className={`chip${key === p.key ? ' on' : ''}`} aria-current={key === p.key || undefined} href={reportsHref(q, { period: p.key === 'month' ? '' : p.key })}>{t(p.label)}</Link>
        ))}
      </nav>
      <ReportFilters
        q={q} from={from} to={to} today={today} people={cfg.team ? look.people.map((p) => ({ id: p.user_id, name: p.name })) : []}
        courses={look.courses.filter((x) => x.is_active || x.id === course).map((x) => ({ id: x.id, name: itemName(x, lang) }))}
      />
      {problem && <p role="alert" className="error">{t(problem.message)}</p>}
      {r && s && (
        <>
          <div className="kpis">
            <Kpi label={t('New leads')} value={s.new} {...against(s.new, trend?.before.leads)} />
            <Kpi label={t('Admitted')} value={s.admitted} {...against(s.admitted, trend?.before.admitted)} />
            <Kpi label={t('Calls')} value={s.calls} {...against(s.calls, trend?.before.calls)} />
            <Kpi label={t('Answered')} value={pct(s.connected, s.calls)} sub={t('{0} answered', s.connected)} />
            <Kpi label={t('Talk time')} value={time(Number(s.talk_sec))} />
            {whole && trend.money && !person && <Kpi label={t('Money taken')} value={taka(trend.now.fees)} {...against(Number(trend.now.fees), trend.before.fees)} />}
          </div>
          {trend && trend.days.length > 0 && (
            <Card title={t('Day by day')}>
              {!whole && <p className="muted">{t('The last 200 days of this time.')}</p>}
              <div className="pair">
                <TrendChart title={t('Leads')} names={[t('New leads'), t('Admitted')]} days={trend.days.map((d) => ({ label: day(d.day), a: d.leads, b: d.admitted }))} />
                <TrendChart title={t('Calls')} names={[t('Calls'), t('Answered')]} days={trend.days.map((d) => ({ label: day(d.day), a: d.calls, b: d.connected }))} />
              </div>
              <details>
                <summary>{t('Show as a table')}</summary>
                <div className="table-wrap tall">
                  <table>
                    <thead><tr><th>{t('Day')}</th><th className="num">{t('New leads')}</th><th className="num">{t('Admitted')}</th><th className="num">{t('Calls')}</th><th className="num">{t('Answered')}</th></tr></thead>
                    <tbody>{[...trend.days].reverse().map((d) => <tr key={d.day}><td className="nw">{day(d.day)}</td><td className="num">{d.leads}</td><td className="num">{d.admitted}</td><td className="num">{d.calls}</td><td className="num">{d.connected}</td></tr>)}</tbody>
                  </table>
                </div>
              </details>
            </Card>
          )}
          {course && <p className="muted">{t('Day by day, the best time to call and WhatsApp are not counted per course.')}</p>}
          <div className="pair">
            {part('summary') && (
              <Card title={t('Of the leads added in this time')}>
                <dl className="kv">
                  <dt>{t('Contacted')}</dt><dd>{s.contacted} <span className="muted">{pct(s.contacted, s.new)}</span></dd>
                  <dt>{t('Admitted')}</dt><dd>{s.cohort_admitted} <span className="muted">{pct(s.cohort_admitted, s.new)}</span></dd>
                  <dt>{t('In Not Now')}</dt><dd>{s.not_now} <span className="muted">{pct(s.not_now, s.new)}</span></dd>
                  <dt>{t('Days to admission')}</dt><dd>{s.days_to_admit ?? '—'}</dd>
                </dl>
              </Card>
            )}
            {part('visits') && (
              <Card title={t('Campus visits')}>
                <dl className="kv">
                  <dt>{t('Came')}</dt><dd>{r.visits.visited} <span className="muted">{t('{0} of them admitted', pct(r.visits.visited_admitted, r.visits.visited))}</span></dd>
                  <dt>{t('Did not come')}</dt><dd>{r.visits.missed}</dd>
                  <dt>{t('Planned')}</dt><dd>{r.visits.planned}</dd>
                  <dt>{t('No visit')}</dt><dd>{r.visits.not_visited} <span className="muted">{t('{0} of them admitted', pct(r.visits.not_visited_admitted, r.visits.not_visited))}</span></dd>
                </dl>
              </Card>
            )}
            {part('pipeline') && <Card title={t('Stages now')}><Bars rows={r.pipeline.map((x) => ({ name: named(x), value: x.all, extra: t('{0} new', x.period) }))} /></Card>}
            {part('sources') && (
              <Card title={t('Sources')}>
                {r.sources.length ? <Bars rows={r.sources.map((x) => ({ name: named(x), value: x.leads, extra: t('{0} admitted', x.admitted) }))} /> : none}
                {r.campaigns.length > 0 && <><h3>{t('Campaigns')}</h3><Bars rows={r.campaigns.map((x) => ({ name: x.name, value: x.leads, extra: t('{0} admitted', x.admitted) }))} /></>}
              </Card>
            )}
            {part('lost') && (
              <Card title={t('Why Not Now')}>
                {r.lost_reasons.length ? <Bars rows={r.lost_reasons.map((x) => ({ name: named(x), value: x.count }))} /> : none}
                {r.lost_from.length > 0 && <><h3>{t('The stage they left from')}</h3><Bars rows={r.lost_from.map((x) => ({ name: named(x), value: x.count }))} /></>}
              </Card>
            )}
            {part('added') && <Card title={t('Who added the leads')}>{r.added_by.length ? <Bars rows={r.added_by.map((x) => ({ name: named(x), value: x.leads, extra: x.imported ? t('{0} imported', x.imported) : '' }))} /> : none}</Card>}
          </div>
          {part('team') && r.team && r.team.length > 0 && (
            <Card title={t('Team')} flush>
              <div className="table-wrap">
                <table>
                  <thead><tr><th>{t('Name')}</th><th className="num">{t('Leads given')}</th><th className="num">{t('Calls')}</th><th className="num">{t('Answered')}</th><th className="num">{t('Talk time')}</th><th className="num">{t('Admitted')}</th><th className="num">{t('Late calls')}</th></tr></thead>
                  <tbody>
                    {r.team.map((x) => (
                      <tr key={x.user_id}>
                        <td className="nw"><Link href={reportsHref(q, { person: x.user_id })}><b>{x.name}</b></Link></td>
                        <td className="num">{x.given}</td><td className="num">{x.calls}</td><td className="num">{x.connected} <span className="muted">{pct(x.connected, x.calls)}</span></td>
                        <td className="num nw">{time(Number(x.talk_sec))}</td><td className="num">{x.admitted}</td><td className="num">{x.overdue}</td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
            </Card>
          )}
          {wa && (
            <Card title={t('WhatsApp opened')} actions={wa.total.opens > 0 && <CsvButton rows={waCsv(wa, t)} name={`whatsapp-${from}-${to}.csv`} />}>
              {wa.total.opens === 0 ? none : (
                <>
                  <div className="kpis">
                    <Kpi label={t('Opened')} value={wa.total.opens} sub={t('{0} not sure', wa.total.unknown)} />
                    <Kpi label={t('Sent')} value={wa.total.sent} sub={t('{0} more probably sent', wa.total.estimated)} />
                    <Kpi label={t('Called')} value={wa.total.called} />
                    <Kpi label={t('Replied')} value={wa.total.replied} />
                  </div>
                  <div className="pair">
                    {!person && wa.people.length > 1 && <div><h3>{t('Who opened it')}</h3><Bars rows={wa.people.map((x) => waBar(x, x.name ?? ''))} /></div>}
                    {wa.days.length > 1 && <div><h3>{t('Day by day')}</h3><Bars rows={wa.days.slice(0, 14).map((x) => waBar(x, day(x.key!)))} /></div>}
                    <div><h3>{t('Opened from')}</h3><Bars rows={wa.sources.map((x) => waBar(x, t(WA_SOURCES[x.key ?? ''] ?? 'Other')))} /></div>
                    {wa.templates.length > 0 && <div><h3>{t('Template')}</h3><Bars rows={wa.templates.slice(0, 10).map((x) => waBar(x, x.name ?? ''))} /></div>}
                  </div>
                  <p className="muted">{t('Done is a message sent or a call made, as the person said. A reply within 7 days counts for the last time WhatsApp was opened before it.')}</p>
                </>
              )}
            </Card>
          )}
          {!course && part('heatmap') && (
            <Card title={t('Best time to call')}>
              {heat.length === 0 ? none : (
                <>
                  <div className="table-wrap">
                    <table className="heat">
                      <thead><tr><td />{hours.map((h) => <th key={h} scope="col">{h}</th>)}</tr></thead>
                      <tbody>
                        {WEEK.map((w) => (
                          <tr key={w.dow}>
                            <th scope="row">{t(w.label)}</th>
                            {hours.map((h) => {
                              const x = cell.get(`${w.dow}-${h}`);
                              const p = x && percent(x.connected, x.calls);
                              const say = x ? `${t(w.label)} ${h}:00 · ${t('{0} of {1} calls answered', x.connected, x.calls)}` : undefined;
                              return <td key={h} title={say} aria-label={say} style={p == null ? undefined : { background: `color-mix(in srgb, var(--c-chart-1) ${12 + Math.round(p * 0.88)}%, var(--c-surface))` }} />;
                            })}
                          </tr>
                        ))}
                      </tbody>
                    </table>
                  </div>
                  <p className="muted">{t('Darker means more of the calls were answered. Hours of the day, calls from the app.')}</p>
                </>
              )}
            </Card>
          )}
        </>
      )}
    </main>
  );
}
