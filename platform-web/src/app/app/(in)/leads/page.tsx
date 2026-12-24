import Link from 'next/link';
import { cookies } from 'next/headers';
import { Icon } from '@/components/console/Icon';
import { Card, Empty, PageHeader, Pill } from '@/components/console/ui';
import { ActForm } from '@/components/web/ActForm';
import { BulkBar, TickAll } from '@/components/web/LeadActs';
import { readLead } from '@/components/web/LeadDetail';
import { ExportButton } from '@/components/web/ExportButton';
import { LeadFilters } from '@/components/web/LeadFilters';
import { LeadKeys } from '@/components/web/LeadKeys';
import { LeadPanel } from '@/components/web/LeadPanel';
import { serverSupabase } from '@/lib/supabase/server';
import { withFormulas } from '@/lib/formula';
import { ownShown } from '@/lib/webForm';
import { moreOffered, OWN_FILTER, ownFilter, type ListKey, type Offered } from '@/lib/webLeadFilters';
import { CHIPS, COLS_COOKIE, COLUMNS, columnsFrom, filtered, hrefWith, isId, listParams, moreColumns, OUTCOME, OWN, pageOf, PAGE_SIZE, RATING, waLink, when, type Query } from '@/lib/webLeads';
import { choicesFor, itemName, leadViews, lookups, tableLists } from '@/lib/webLookups';
import { getWebLang, getWebT, webState } from '@/lib/webSession';

const WRAPS = new Set(['course', 'tags', 'area']);

type Lead = {
  id: string; name: string | null; phone: string | null; stage_id: string; rating: string | null; score: number | null; assigned_to: string | null;
  source_id: string | null; course_ids: string[] | null; next_follow_up_at: string | null; created_at: string; closed_at: string | null;
  starred: boolean; ai_chance: number | null; whatsapp_number: string | null; whatsapp_username: string | null; stage_since: string | null; admitted_at: string | null;
  papers: { required: number; received: number } | null;
  last_touch: { kind: string; at: string; by: string | null; outcome: string | null; text: string | null } | null;
};

/** What some columns need besides the list, read for the leads of this page only. */
type More = {
  id: string; area?: string | null; email?: string | null; guardian_name?: string | null; guardian_phone?: string | null; referred_by?: string | null;
  campaign_id?: string | null; lead_type_id?: string | null; branch_id?: string | null; lead_tags?: { tag_id: string }[]; custom?: Record<string, unknown> | null;
};

// The leads table (§9.1 10.4): the app's list with its rights, filters and saved views, and a side panel for one lead.
export default async function WebLeads({ searchParams }: { searchParams: Promise<Record<string, string | string[] | undefined>> }) {
  const state = await webState();
  const supabase = await serverSupabase();
  if (state.kind !== 'in' || !supabase) return null; // the layout says why
  const t = await getWebT();
  const lang = await getWebLang();
  const q: Query = Object.fromEntries(Object.entries(await searchParams).map(([k, v]) => [k, Array.isArray(v) ? v[0] : v]));
  const open = isId(q.lead) ? q.lead : null;
  const [look, views, lists] = await Promise.all([lookups(state.member.institution_id), leadViews(), tableLists()]);
  const view = views.find((v) => v.id === q.view) ?? null;
  const p = listParams(q, state.boot.profile.id, view);
  const [{ data, error }, lead, { data: may }, { data: mayExport }] = await Promise.all([
    supabase.rpc('leads_list', { p: p as never }), open ? readLead(open) : null, supabase.rpc('has_permission', { p_perm: 'leads.create' }), supabase.rpc('has_permission', { p_perm: 'leads.export' }),
  ]);
  const { rows = [], total = 0 } = (data ?? {}) as unknown as { rows?: Lead[]; total?: number };
  const columns = columnsFrom((await cookies()).get(COLS_COOKIE)?.value, lists.fields.map((f) => f.key));
  const wanted = rows.length ? moreColumns(columns) : null;
  const extra = new Map<string, More>();
  const now = new Date();
  if (wanted) {
    const got = await supabase.from('leads').select(wanted as '*').in('id', rows.map((l) => l.id));
    for (const x of (got.data ?? []) as unknown as More[]) {
      const l = rows.find((y) => y.id === x.id);
      extra.set(x.id, x.custom === undefined || !l ? x : { ...x, custom: withFormulas(lists.fields, x.custom, l, look.timeZone, now) });
    }
  }
  const page = pageOf(q);
  const pages = Math.max(1, Math.ceil(total / PAGE_SIZE));
  const at = (iso: string | null) => when(iso, lang, look.timeZone, now);
  const options = (list: { id: string; name: string; name_bn?: string | null; is_active: boolean }[], keep?: string) =>
    list.filter((x) => x.is_active || x.id === keep).map((x) => ({ id: x.id, name: itemName(x, lang) }));
  const cell = (key: string, l: Lead) => {
    switch (key) {
      case 'phone': return l.phone && <a href={`tel:${l.phone}`}>{l.phone}</a>;
      case 'stage': return itemName(look.stages.find((s) => s.id === l.stage_id), lang);
      case 'rating': return l.rating && RATING[l.rating] ? <Pill tone={RATING[l.rating].tone}>{t(RATING[l.rating].label)}</Pill> : null;
      case 'course': return (l.course_ids ?? []).map((id) => itemName(look.courses.find((c) => c.id === id), lang)).filter(Boolean).join(', ');
      case 'source': return itemName(look.sources.find((s) => s.id === l.source_id), lang);
      case 'who': return look.people.find((x) => x.user_id === l.assigned_to)?.name ?? '';
      case 'next': return l.next_follow_up_at && <Pill tone={new Date(l.next_follow_up_at) < now ? 'danger' : 'info'}>{at(l.next_follow_up_at)}</Pill>;
      case 'touch': return l.last_touch && (
        <><span>{l.last_touch.kind === 'note' ? t('Note') : t(OUTCOME[l.last_touch.outcome ?? ''] ?? 'Call')}</span>{' '}
          <span className="muted">{at(l.last_touch.at)}</span></>
      );
      case 'score': return l.score;
      case 'chance': return l.ai_chance == null ? null : `${Math.round(l.ai_chance)}%`;
      case 'added': return at(l.created_at);
      case 'since': return l.stage_since && t('{0} days', Math.max(0, Math.floor((now.getTime() - Date.parse(l.stage_since)) / 86_400_000)));
      case 'papers': return l.papers && `${l.papers.received}/${l.papers.required}`;
      case 'whatsapp': {
        const to = waLink(l.whatsapp_number);
        return to ? <a href={to} target="_blank" rel="noreferrer">{l.whatsapp_number}</a> : l.whatsapp_username && `@${l.whatsapp_username}`;
      }
      case 'admitted': return at(l.admitted_at);
    }
    const x = extra.get(l.id);
    if (!x) return null;
    const named = (list: { id: string; name: string }[], id: string | null | undefined) => list.find((y) => y.id === id)?.name;
    switch (key) {
      case 'tags': return look.tags.filter((g) => x.lead_tags?.some((y) => y.tag_id === g.id)).map((g) => g.name).join(', ');
      case 'area': return x.area;
      case 'guardian': return <>{x.guardian_name}{x.guardian_phone && <> <a href={`tel:${x.guardian_phone}`}>{x.guardian_phone}</a></>}</>;
      case 'email': return x.email && <a href={`mailto:${x.email}`}>{x.email}</a>;
      case 'campaign': return named(lists.campaigns, x.campaign_id);
      case 'type': return named(lists.types, x.lead_type_id);
      case 'branch': return named(lists.branches, x.branch_id);
      case 'referred': return x.referred_by;
    }
    const f = lists.fields.find((y) => OWN + y.key === key);
    const v = f && ownShown(f, x.custom?.[f.key], lang, t);
    return v && (v.href ? <a href={v.href} {...(f.type === 'url' && { target: '_blank', rel: 'noreferrer' })}>{v.text}</a> : v.text);
  };
  const choices = choicesFor(look, null, lang);
  const own = lists.fields.filter((f) => f.type !== 'file' && f.type !== 'photo').map((f) => ({ id: f.key, name: (lang === 'bn' && f.label_bn) || f.label_en }));
  const shown: { key: string; label: string; sort?: string }[] = [
    ...COLUMNS.filter((c) => columns.includes(c.key)).map((c) => ({ ...c, label: t(c.label) })),
    ...own.map((f) => ({ key: OWN + f.id, label: f.name })).filter((c) => columns.includes(c.key)),
  ];
  const byKey: Record<ListKey, { id: string; name: string; name_bn?: string | null; is_active: boolean }[]> = { ...lists, tags: look.tags, reasons: look.reasons };
  const more = moreOffered(lists.settings, q, (k) => byKey[k].some((x) => x.is_active)).filter((f) => f.key !== 'ai' || lists.ai)
    .map((f) => ({ f, options: f.list ? options(byKey[f.list], q[f.key]) : f.choices!.map(([id, name]) => ({ id, name: t(name) })) }))
    .map(({ f, options }): Offered => ({ key: f.key, label: t(f.label), days: f.days, options }));
  const ownOffered = lists.fields.filter((f) => !['file', 'photo', 'formula'].includes(f.type)).filter((f) => !lists.settings.off.has('own_fields') || q[OWN_FILTER + f.key]).map((f) => ownFilter(f, lang, t));
  return (
    <main className="wide full">
      <PageHeader title={view ? view.name : t('Leads')} subtitle={t('{0} leads', total.toLocaleString('en-IN'))} actions={(may || mayExport) && (
        <>
          {mayExport && total > 0 && <ExportButton href={hrefWith(q, { lead: '', page: '' }).replace('/app/leads', '/app/leads/csv')} />}
          {may && <Link className="btn" href="/app/leads/new"><Icon name="plus" size={16} /> {t('Add a lead')}</Link>}
        </>
      )} />
      <nav className="filters" aria-label={t('Quick filters')}>
        {CHIPS.map((c) => {
          const on = !view && (q.chip ?? 'open') === c.key;
          return <Link key={c.key} className={`chip${on ? ' on' : ''}`} aria-current={on || undefined} href={hrefWith(q, { chip: c.key === 'open' ? '' : c.key, view: '', lead: '', sort: '' })}>{t(c.label)}</Link>;
        })}
        {views.filter((v) => v.chip || v.id === view?.id).map((v) => (
          <Link key={v.id} className={`chip${v.id === view?.id ? ' on' : ''}`} href={hrefWith({ sort: '' }, { view: v.id })}><Icon name="layers" size={14} /> {v.name}</Link>
        ))}
        {filtered(q) && <Link className="chip" href="/app/leads"><Icon name="close" size={14} /> {t('Clear filters')}</Link>}
      </nav>
      <LeadFilters
        q={q} columns={columns} sort={String(p.sort)}
        stages={options(look.stages, q.stage)} sources={options(look.sources, q.source)} courses={options(look.courses, q.course)}
        people={look.people.map((x) => ({ id: x.user_id, name: x.name }))}
        off={[...lists.settings.off]} more={[...more, ...ownOffered]} own={own}
      />
      {q.view && !view && <p role="alert" className="error">{t('This view is gone, or no longer shared with you.')}</p>}
      {error && <p role="alert" className="error">{t(error.message)}</p>}
      <div className={open ? 'with-panel' : undefined}>
        <Card flush>
          {rows.length === 0 ? !error && <Empty title={t('No lead here')} hint={filtered(q) ? t('Try fewer filters.') : t('New leads show here as soon as somebody adds one.')} /> : (
            <ActForm back={hrefWith(q, {})} className="selectable" errorFirst>
              <div className="table-wrap">
              <table>
                <thead>
                  <tr>
                    <th><TickAll /></th>
                    <th>{t('Name')}</th>
                    {shown.map((c) => (
                      <th key={c.key} aria-sort={c.sort && p.sort === c.sort ? 'other' : undefined}>
                        {c.sort ? <Link href={hrefWith(q, { sort: c.sort })}>{c.label}{p.sort === c.sort ? ' ▾' : ''}</Link> : c.label}
                      </th>
                    ))}
                  </tr>
                </thead>
                <tbody>
                  {rows.map((l) => (
                    <tr key={l.id} data-open={l.id === open} className={l.id === open ? 'row-on' : undefined}>
                      <td><input type="checkbox" name="id" value={l.id} aria-label={t('Tick {0}', l.name || l.phone || '')} /></td>
                      <td className="nw">
                        <Link href={hrefWith(q, { lead: l.id })} scroll={false}><b>{l.name || t('No name')}</b></Link>
                        {l.starred && <span title={t('Starred')}> ★</span>}
                      </td>
                      {shown.map((c) => <td key={c.key} className={WRAPS.has(c.key) || c.key.startsWith(OWN) ? undefined : 'nw'}>{cell(c.key, l)}</td>)}
                    </tr>
                  ))}
                </tbody>
              </table>
              </div>
              <BulkBar stages={choices.stages} tags={choices.tags} people={choices.people} />
            </ActForm>
          )}
        </Card>
        {open && lead && <LeadPanel data={lead} look={look} t={t} lang={lang} back={hrefWith(q, {})} close={hrefWith(q, { lead: '' })} />}
      </div>
      {pages > 1 && (
        <nav className="row" aria-label={t('Pages')}>
          {page > 1 && <Link className="btn secondary small" href={hrefWith(q, { page: String(page - 1), lead: '' })}>{t('Previous')}</Link>}
          <span className="muted">{t('{0} of {1}', page, pages)}</span>
          {page < pages && <Link className="btn secondary small" href={hrefWith(q, { page: String(page + 1), lead: '' })}>{t('Next')}</Link>}
        </nav>
      )}
      <p className="muted hide-sm">{t('Keys: J and K next and previous lead, X ticks, Enter the full page, Esc closes, / searches.')}</p>
      <LeadKeys open={open} close={hrefWith(q, { lead: '' })} rows={rows.map((l) => ({ id: l.id, panel: hrefWith(q, { lead: l.id }), page: `/app/leads/${l.id}` }))} />
    </main>
  );
}
