import Link from 'next/link';
import { Card, Empty, PageHeader } from '@/components/console/ui';
import { serverSupabase } from '@/lib/supabase/server';
import { compareHref, detailText, hasRecords, METRICS, readCompare } from '@/lib/webCompare';
import { isId } from '@/lib/webLeads';
import { lookups } from '@/lib/webLookups';
import { getWebLang, getWebT, webState } from '@/lib/webSession';

type Drill = { count: number; more: boolean; items: { lead_id: string; name: string; at: string; detail: string | null; amount: number | null }[] };

// The records behind one number of a comparison (§4.8).
export default async function CompareRecords({ searchParams }: { searchParams: Promise<Record<string, string | string[] | undefined>> }) {
  const state = await webState();
  const supabase = await serverSupabase();
  if (state.kind !== 'in' || !supabase) return null; // the layout says why
  const [t, lang, raw, look] = await Promise.all([getWebT(), getWebLang(), searchParams, lookups(state.member.institution_id)]);
  const q: Record<string, string> = Object.fromEntries(Object.entries(raw).filter((e): e is [string, string] => typeof e[1] === 'string'));
  const c = readCompare(q.back);
  const crumbs = <><Link href="/app/reports">{t('Reports')}</Link> / <Link href={compareHref(c, isId(q.report) ? q.report : null)}>{t('Compare')}</Link></>;
  const day = /^\d{4}-\d{2}-\d{2}$/;
  if (!isId(q.user) || !(q.metric in METRICS) || !hasRecords(q.metric) || !day.test(q.from ?? '') || !day.test(q.to ?? '')) {
    return <main><PageHeader crumbs={crumbs} title={t('Compare')} /><Card><Empty title={t('Nothing in this time.')} /></Card></main>;
  }
  const skip = Math.min(100_000, Math.max(0, Math.floor(Number(q.skip) || 0)));
  const { data, error } = await supabase.rpc('compare_drilldown', { p_user: q.user, p_metric: q.metric, p_from: q.from, p_to: q.to, p_offset: skip, p_filters: c.filters as never });
  const d = data as unknown as Drill | null;
  const locale = lang === 'bn' ? 'bn-BD-u-nu-latn' : 'en-GB';
  const on = (iso: string) => new Intl.DateTimeFormat(locale, { day: 'numeric', month: 'short', year: 'numeric', timeZone: 'UTC' }).format(new Date(`${iso}T00:00:00Z`));
  const at = (iso: string) => new Intl.DateTimeFormat(locale, { day: 'numeric', month: 'short', hour: 'numeric', minute: '2-digit', timeZone: look.timeZone }).format(new Date(iso));
  const page = (n: number) => `/app/reports/compare/records?${new URLSearchParams({ ...q, skip: String(n) })}`;
  return (
    <main>
      <PageHeader crumbs={crumbs} title={`${q.name ? `${q.name} · ` : ''}${t(METRICS[q.metric])}`} />
      {error && <p role="alert" className="error">{t(error.message)}</p>}
      {d && (
        <Card>
          <p className="muted" style={{ marginTop: 0 }}>{on(q.from)} – {on(q.to)} · {t('{0} records', d.count)}</p>
          {d.items.length === 0 ? <Empty title={t('Nothing in this time.')} hint={t('Only records of leads you may see are listed.')} /> : (
            <div className="table-wrap">
              <table>
                <thead><tr><th>{t('Lead')}</th><th>{t('Time')}</th><th>{t('Details')}</th>{q.metric === 'fees' && <th className="num">{t('Taka')}</th>}</tr></thead>
                <tbody>
                  {d.items.map((x, i) => (
                    <tr key={i}><td><Link href={`/app/leads/${x.lead_id}`}>{x.name}</Link></td><td>{at(x.at)}</td><td>{detailText(q.metric, x.detail, t)}</td>{q.metric === 'fees' && <td className="num">{x.amount === null ? '' : `৳${Math.round(x.amount).toLocaleString('en-IN')}`}</td>}</tr>
                  ))}
                </tbody>
              </table>
            </div>
          )}
          {(skip > 0 || d.more) && <p className="row">{skip > 0 && <Link className="btn secondary" href={page(Math.max(0, skip - 100))}>{t('Newer')}</Link>}{d.more && <Link className="btn secondary" href={page(skip + 100)}>{t('Older')}</Link>}</p>}
        </Card>
      )}
    </main>
  );
}
