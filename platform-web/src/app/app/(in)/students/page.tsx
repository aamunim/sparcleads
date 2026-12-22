import Link from 'next/link';
import { Icon } from '@/components/console/Icon';
import { Card, Empty, Meter, PageHeader, Pill } from '@/components/console/ui';
import { readLead } from '@/components/web/LeadDetail';
import { LeadKeys } from '@/components/web/LeadKeys';
import { LeadPanel } from '@/components/web/LeadPanel';
import { StudentFilters } from '@/components/web/StudentFilters';
import { taka } from '@/lib/consoleUi';
import { serverSupabase } from '@/lib/supabase/server';
import { isId, pageOf, when, type Query } from '@/lib/webLeads';
import { itemName, lookups } from '@/lib/webLookups';
import { getWebLang, getWebT, webState } from '@/lib/webSession';
import { STUDENT_CHIPS, STUDENT_PAGE, studentParams, studentsHref, yearOf, type Summary } from '@/lib/webStudents';

type Student = {
  id: string; name: string | null; phone: string | null; student_ref: string | null; admitted_at: string; course: string | null; course_bn: string | null;
  batch: string | null; section: string | null; assigned_name: string | null; papers_missing: number; fee_due: number | null; fee_paid: number | null;
  wf_next: string | null; wf_next_ready: boolean; confirmed_at: string | null; starred: boolean;
};
type Step = { key: string; label: string; label_bn: string | null };

// The students table (§9.1 10.4): the app's Students tab on a wide screen, with the same people let in.
export default async function WebStudents({ searchParams }: { searchParams: Promise<Record<string, string | string[] | undefined>> }) {
  const state = await webState();
  const supabase = await serverSupabase();
  if (state.kind !== 'in' || !supabase) return null; // the layout says why
  const t = await getWebT();
  const lang = await getWebLang();
  if (!state.students) return <main><Card><Empty title={t('Students are not open for you')} hint={t('An admin decides who sees them: Settings → Students in the app.')} /></Card></main>;
  const q: Query = Object.fromEntries(Object.entries(await searchParams).map(([k, v]) => [k, Array.isArray(v) ? v[0] : v]));
  const open = isId(q.lead) ? q.lead : null;
  const [{ data: years, error: yearError }, { data: fees }, look] = await Promise.all([
    supabase.from('academic_years').select('id, status, is_current').neq('status', 'archived'),
    supabase.rpc('can_use_fees'), lookups(state.member.institution_id),
  ]);
  const money = fees === true;
  const year = yearOf(q, (years ?? []) as unknown as Summary['years']);
  const p = studentParams(q, year, money);
  const [{ data, error }, { data: sum }, { data: batches }, lead] = await Promise.all([
    supabase.rpc('students_list', { p: p as never }), supabase.rpc('students_summary', { p_year_id: year as never }),
    isId(q.course) ? supabase.from('batches').select('id, name').eq('course_id', q.course).order('sort_order') : { data: [] },
    open ? readLead(open) : null,
  ]);
  const { rows = [], total = 0, steps = [] } = (data ?? {}) as unknown as { rows?: Student[]; total?: number; steps?: Step[] };
  const s = sum as unknown as Summary | null;
  const page = pageOf(q);
  const pages = Math.max(1, Math.ceil(total / STUDENT_PAGE));
  const at = (iso: string) => when(iso, lang, look.timeZone).replace(/,? \d{1,2}:.*$/, '');
  const step = (key: string) => { const x = steps.find((y) => y.key === key); return x ? (lang === 'bn' && x.label_bn) || x.label : key; };
  const problem = error ?? yearError;
  return (
    <main className="wide full">
      <PageHeader title={t('Students')} subtitle={t('{0} students', total.toLocaleString('en-IN'))} />
      <nav className="filters" aria-label={t('Quick filters')}>
        {STUDENT_CHIPS.filter((c) => (money || !c.money) && (!c.hideZero || q.chip === c.key || (s && c.count && Number(s[c.count]) > 0))).map((c) => {
          const on = p.chip === c.key;
          return (
            <Link key={c.key} className={`chip${on ? ' on' : ''}`} aria-current={on || undefined} href={studentsHref(q, { chip: c.key === 'all' ? '' : c.key, lead: '' })}>
              {t(c.label)}{s && c.count ? ` ${Number(s[c.count])}` : ''}
            </Link>
          );
        })}
        {(q.q || q.course || q.chip) && <Link className="chip" href="/app/students"><Icon name="close" size={14} /> {t('Clear filters')}</Link>}
      </nav>
      <StudentFilters
        q={q} year={year} sort={String(p.sort)} money={money}
        years={(s?.years ?? []).map((y) => ({ id: y.id, name: y.name }))} batches={batches ?? []}
        courses={look.courses.filter((c) => c.is_active || c.id === q.course).map((c) => ({ id: c.id, name: itemName(c, lang) }))}
      />
      {problem && <p role="alert" className="error">{t(problem.message)}</p>}
      <div className={open ? 'with-panel' : undefined}>
        <Card flush>
          {rows.length === 0 ? !problem && <Empty title={t('No student here')} hint={t('Admitted leads show here.')} /> : (
            <div className="table-wrap">
              <table>
                <thead>
                  <tr>
                    <th>{t('Student ID')}</th><th>{t('Name')}</th><th>{t('Phone')}</th><th>{t('Course')}</th><th>{t('Batch and section')}</th>
                    <th>{t('Papers')}</th>{money && <><th className="num">{t('Paid')}</th><th className="num">{t('Due')}</th></>}
                    <th>{t('Next step')}</th><th>{t('Admitted')}</th><th>{t('With')}</th>
                  </tr>
                </thead>
                <tbody>
                  {rows.map((l) => (
                    <tr key={l.id} data-open={l.id === open} className={l.id === open ? 'row-on' : undefined}>
                      <td className="nw">{l.student_ref}</td>
                      <td className="nw"><Link href={studentsHref(q, { lead: l.id })} scroll={false}><b>{l.name || t('No name')}</b></Link>{l.starred && <span title={t('Starred')}> ★</span>}</td>
                      <td className="nw">{l.phone && <a href={`tel:${l.phone}`}>{l.phone}</a>}</td>
                      <td>{(lang === 'bn' && l.course_bn) || l.course}</td>
                      <td className="nw">{[l.batch, l.section].filter(Boolean).join(' · ')}</td>
                      <td>{l.papers_missing > 0 ? <Pill tone="warn">{t('{0} missing', l.papers_missing)}</Pill> : ''}</td>
                      {money && <><td className="num">{Number(l.fee_paid) ? taka(l.fee_paid) : ''}</td><td className="num">{Number(l.fee_due) > 0 ? <Pill tone="danger">{taka(l.fee_due)}</Pill> : ''}</td></>}
                      <td className="nw">{l.confirmed_at ? <Pill tone="ok">{t('Confirmed')}</Pill> : l.wf_next ? <Pill tone={l.wf_next_ready ? 'info' : 'neutral'}>{step(l.wf_next)}</Pill> : ''}</td>
                      <td className="nw">{at(l.admitted_at)}</td>
                      <td className="nw">{l.assigned_name}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          )}
        </Card>
        {open && lead && <LeadPanel data={lead} look={look} t={t} lang={lang} back={studentsHref(q, {})} close={studentsHref(q, { lead: '' })} />}
      </div>
      {pages > 1 && (
        <nav className="row" aria-label={t('Pages')}>
          {page > 1 && <Link className="btn secondary small" href={studentsHref(q, { page: String(page - 1), lead: '' })}>{t('Previous')}</Link>}
          <span className="muted">{t('{0} of {1}', page, pages)}</span>
          {page < pages && <Link className="btn secondary small" href={studentsHref(q, { page: String(page + 1), lead: '' })}>{t('Next')}</Link>}
        </nav>
      )}
      {!!s?.seats.length && (
        <Card title={t('Seats')}>
          <div className="grid">
            {s.seats.map((x) => (
              <div key={x.batch_id}>
                <div style={{ display: 'flex', gap: 8 }}><span style={{ flex: 1 }}>{x.course} · {x.batch}</span><b>{x.taken} / {x.capacity}</b></div>
                <Meter used={x.taken} max={x.capacity} />
              </div>
            ))}
          </div>
        </Card>
      )}
      <LeadKeys open={open} close={studentsHref(q, { lead: '' })} rows={rows.map((l) => ({ id: l.id, panel: studentsHref(q, { lead: l.id }), page: `/app/leads/${l.id}` }))} />
    </main>
  );
}
