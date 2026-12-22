import Link from 'next/link';
import { Card, Empty, Kpi, PageHeader, Pill } from '@/components/console/ui';
import { greeting, taka } from '@/lib/consoleUi';
import { serverSupabase } from '@/lib/supabase/server';
import { hoursMinutes, NEXT_CALLS, type HomeSummary, type NextCalls } from '@/lib/web';
import { when } from '@/lib/webLeads';
import { timeZone } from '@/lib/webLookups';
import { getWebLang, getWebT, webState } from '@/lib/webSession';

type Due = { rows: { id: string; name: string | null; phone: string | null; stage_id: string; next_follow_up_at: string }[]; total: number };

// The dashboard: today's numbers and whose turn it is to be called. The same calls as the app's Home.
export default async function WebHome() {
  const state = await webState();
  const supabase = await serverSupabase();
  if (state.kind !== 'in' || !supabase) return null; // the layout says why
  const t = await getWebT();
  const lang = await getWebLang();
  const mine = (next: string) => supabase.rpc('leads_list', {
    p: { next_call: next, assigned_to: [state.boot.profile.id], sort: 'next_call', limit: 8 },
  });
  const [{ data: sum, error }, { data: counts }, { data: late }, { data: today }, { data: stages }, tz] = await Promise.all([
    supabase.rpc('home_summary'), supabase.rpc('leads_next_call_counts'), mine('overdue'), mine('today'),
    supabase.from('pipeline_stages').select('id, name'),
    timeZone(state.member.institution_id),
  ]);
  if (error) return <main><Card><p role="alert" className="error">{t(error.message)}</p><p><a href="/app" className="btn secondary">{t('Try again')}</a></p></Card></main>;
  const s = sum as unknown as HomeSummary;
  const c = counts as unknown as NextCalls | null;
  const seen = new Set<string>();
  const due = [...((late as unknown as Due | null)?.rows ?? []), ...((today as unknown as Due | null)?.rows ?? [])]
    .filter((l) => !seen.has(l.id) && seen.add(l.id)).slice(0, 8);
  const stage = new Map((stages ?? []).map((x) => [x.id, x.name]));
  const [h, m] = hoursMinutes(Number(s.talk_sec));
  const name = (state.boot.profile.full_name ?? '').trim().split(/\s+/)[0];
  return (
    <main>
      <PageHeader
        title={`${t(greeting())}${name ? `, ${name}` : ''}`}
        subtitle={s.scope === 'team' ? t('Today, the whole team') : t('Today, your own work')}
      />
      <div className="kpis">
        <Kpi label={t('Calls')} value={s.calls} sub={t('{0} answered', s.answered)} />
        <Kpi label={t('Talk time')} value={h ? t('{0} h {1} min', h, m) : t('{0} min', m)} />
        <Kpi label={t('New leads')} value={s.leads_today} />
        <Kpi label={t('Admitted')} value={s.admitted_today} />
        <Kpi label={t('Visits')} value={s.visits_today} />
        {s.taken_today != null && <Kpi label={t('Money taken')} value={taka(s.taken_today)} />}
      </div>
      <div className="split">
        <div className="main-col">
          <Card title={t('Whom to call')} flush>
            {due.length === 0 ? <Empty title={t('Nobody is waiting for your call')} hint={t('Late and today\'s next calls of your own leads show here.')} /> : (
              <div className="table-wrap">
                <table>
                  <thead><tr><th>{t('Name')}</th><th>{t('Phone')}</th><th>{t('Stage')}</th><th>{t('Next call')}</th></tr></thead>
                  <tbody>
                    {due.map((l) => {
                      const isLate = new Date(l.next_follow_up_at) < new Date();
                      return (
                        <tr key={l.id}>
                          <td><Link href={`/app/leads/${l.id}`}><b>{l.name || t('No name')}</b></Link></td>
                          <td>{l.phone && <a href={`tel:${l.phone}`}>{l.phone}</a>}</td>
                          <td>{stage.get(l.stage_id) ?? ''}</td>
                          <td><Pill tone={isLate ? 'danger' : 'info'}>{when(l.next_follow_up_at, lang, tz)}</Pill></td>
                        </tr>
                      );
                    })}
                  </tbody>
                </table>
              </div>
            )}
          </Card>
        </div>
        {c && (
          <div className="side-col">
            <Card title={t('Next calls')}>
              <ul className="list">
                {NEXT_CALLS.map((x) => (
                  <li key={x.key}><span className="grow">{x.chip ? <Link href={`/app/leads?chip=${x.chip}`}>{t(x.label)}</Link> : t(x.label)}</span><Pill tone={c[x.key] ? x.tone : 'neutral'}>{c[x.key]}</Pill></li>
                ))}
              </ul>
            </Card>
          </div>
        )}
      </div>
    </main>
  );
}
