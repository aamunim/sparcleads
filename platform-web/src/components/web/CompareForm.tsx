'use client';

import { useRouter } from 'next/navigation';
import { useState, useTransition } from 'react';
import { saveCompare } from '@/app/app/(in)/reports/compare/actions';
import { useT } from '@/components/console/Lang';
import { SaveReport, type Kept } from '@/components/web/SaveReport';
import { chosen, compareHref, METRICS, PICKS, SPANS, SPANS_B, type Compare, type Group } from '@/lib/webCompare';

type Item = { id: string; name: string };

/** Who, which two times, which activities. "Compare" puts it in the address, so it can be kept or sent. */
export function CompareForm({ first, report, people, teams, lists, money, share }: {
  first: Compare; report: Kept; people: Item[]; teams: Item[]; lists: { [K in (typeof PICKS)[number]]: Item[] }; money: boolean; share: boolean;
}) {
  const t = useT();
  const router = useRouter();
  const [c, setC] = useState(first);
  const [busy, go] = useTransition();
  const put = (x: Partial<Compare>) => setC((o) => ({ ...o, ...x }));
  const flip = (list: string[], id: string) => (list.includes(id) ? list.filter((x) => x !== id) : [...list, id]);
  const same = (a: Group, b: Group) => a.kind === b.kind && a.leader_id === b.leader_id && a.team_id === b.team_id;
  const add = (g: Group) => { if (!c.groups.some((x) => same(x, g))) put({ groups: [...c.groups, g] }); };
  const everyone: Group = { name: t('Everyone'), kind: 'all' };
  // Somebody a colleague put in a shared comparison may not be in this person's list.
  const shown = [...people, ...c.people.filter((id) => !people.some((p) => p.id === id)).map((id) => ({ id, name: c.names[id] ?? '—' }))];
  const count = PICKS.reduce((n, k) => n + (c.filters[k]?.length ?? 0), 0);
  const names = { course_ids: t('Course'), source_ids: t('Source'), branch_ids: t('Branch') };
  const check = (label: string, on: boolean, change: () => void, key: string) => <label key={key} className="check"><input type="checkbox" checked={on} onChange={change} /> {label}</label>;
  return (
    <form className="card builder" aria-busy={busy} onSubmit={(e) => { e.preventDefault(); go(() => router.push(compareHref(c, report?.id))); }}>
      <fieldset style={{ marginTop: 0 }}>
        <legend>{t('People')}</legend>
        <div className="ticks">{shown.map((p) => check(p.name, c.people.includes(p.id), () => put({ people: flip(c.people, p.id), names: { ...c.names, [p.id]: p.name } }), p.id))}</div>
      </fieldset>
      {(people.length > 1 || c.groups.length > 0) && (
        <fieldset>
          <legend>{t('Groups')}</legend>
          <div className="ticks">
            {check(everyone.name, c.groups.some((g) => g.kind === 'all'), () => put({ groups: c.groups.some((g) => g.kind === 'all') ? c.groups.filter((g) => g.kind !== 'all') : [...c.groups, everyone] }), 'all')}
            {c.groups.filter((g) => g.kind !== 'all').map((g) => check(g.name, true, () => put({ groups: c.groups.filter((x) => !same(x, g)) }), `${g.kind}${g.leader_id}${g.team_id}`))}
            {teams.length > 0 && (
              <select aria-label={t('Add a team')} value="" onChange={(e) => { const x = teams.find((y) => y.id === e.target.value); if (x) add({ name: x.name, kind: 'team', team_id: x.id }); }}>
                <option value="">{t('Add a team')}</option>{teams.map((x) => <option key={x.id} value={x.id}>{x.name}</option>)}
              </select>
            )}
            <select aria-label={t('Add a person with their team')} value="" onChange={(e) => { const x = people.find((y) => y.id === e.target.value); if (x) add({ name: t('Team of {0}', x.name), kind: 'leader', leader_id: x.id }); }}>
              <option value="">{t('Add a person with their team')}</option>{people.map((x) => <option key={x.id} value={x.id}>{x.name}</option>)}
            </select>
          </div>
        </fieldset>
      )}
      <div className="fields">
        <label>{t('Time A')}<select value={c.period_a} onChange={(e) => put({ period_a: e.target.value })}>{Object.entries(SPANS).map(([k, l]) => <option key={k} value={k}>{t(l)}</option>)}</select></label>
        <label>{t('Time B')}<select value={c.period_b} onChange={(e) => put({ period_b: e.target.value })}>{Object.entries(SPANS_B).map(([k, l]) => <option key={k} value={k}>{t(l)}</option>)}</select></label>
        {c.groups.some((g) => g.kind === 'team') && (
          <label>{t('Whose work counts for a team')}
            <select value={c.team_history} onChange={(e) => put({ team_history: e.target.value })}><option value="then">{t('Who was in it at the time')}</option><option value="current">{t('Who is in it now')}</option></select>
          </label>
        )}
      </div>
      <fieldset>
        <legend>{t('Activities')}</legend>
        <div className="ticks">{Object.entries(METRICS).filter(([m]) => money || m !== 'fees').map(([m, l]) => check(t(l), c.metrics.includes(m), () => put({ metrics: flip(c.metrics, m) }), m))}</div>
      </fieldset>
      <details>
        <summary>{count ? t('Filters ({0})', count) : t('Filters')}</summary>
        <p className="muted">{t('Only work on leads of these counts, in both times.')}</p>
        {PICKS.filter((k) => lists[k].length > 0).map((k) => (
          <fieldset key={k}><legend>{names[k]}</legend><div className="ticks">{lists[k].map((x) => check(x.name, !!c.filters[k]?.includes(x.id), () => put({ filters: { ...c.filters, [k]: flip(c.filters[k] ?? [], x.id) } }), x.id))}</div></fieldset>
        ))}
      </details>
      <div className="form-end">
        <button className="btn" disabled={busy || !chosen(c) || !c.metrics.length}>{busy ? t('Working…') : t('Compare')}</button>
        <SaveReport report={report} share={share} busy={busy || !chosen(c) || !c.metrics.length} shareLabel={t('Share with everyone who may compare')} save={(id, name, shared) => saveCompare({ id, name, config: c, shared })} href={(id) => compareHref(c, id)} />
      </div>
    </form>
  );
}
