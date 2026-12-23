'use client';

import { useRouter } from 'next/navigation';
import { useState, useTransition } from 'react';
import { saveReport } from '@/app/app/(in)/reports/builder/actions';
import { useLang, useT } from '@/components/console/Lang';
import { SaveReport, type Kept } from '@/components/web/SaveReport';
import { BUILDER_PERIODS, builderHref, configFrom, dims, filterCount, fits, measures, SOURCES, type Config, type FILTER_KEYS, type OwnDim, type Source } from '@/lib/webBuilder';

type Item = { id: string; name: string };
export type Lists = { [K in (typeof FILTER_KEYS)[number]]: Item[] };

/** What to count, how to split it, the time and the filters. "Show" puts it in the address, so it can be kept or sent. */
export function BuilderForm({ first, report, own, lists, departments, money, share }: {
  first: Config; report: Kept; own: OwnDim[]; lists: Lists; departments: boolean; money: boolean; share: boolean;
}) {
  const t = useT();
  const bangla = useLang() === 'bn';
  const router = useRouter();
  const [c, setC] = useState(first);
  const [busy, go] = useTransition();
  const put = (x: Partial<Config>) => setC((o) => ({ ...o, ...x }));
  const split = dims(c.source, own, departments, bangla);
  const [d1 = '', d2 = ''] = c.group_by;
  const count = filterCount(c.filters);
  const group = (i: 0 | 1, d: string) => put({ group_by: (i ? [d1, d] : d ? [d, d === d2 ? '' : d2] : []).filter(Boolean) });
  const pick = (list: string[] | undefined, id: string) => (list?.includes(id) ? list.filter((x) => x !== id) : [...(list ?? []), id]);
  const names: Record<(typeof FILTER_KEYS)[number], string> = { course_ids: t('Course'), source_ids: t('Source'), branch_ids: t('Branch'), department_ids: t('Department'), stage_ids: t('Stage'), event_ids: t('Met at the event') };
  const ticks = (title: string, items: { id: string; name: string }[], on: string[] | undefined, flip: (id: string) => void) => items.length > 0 && (
    <fieldset key={title}><legend>{title}</legend><div className="ticks">{items.map((x) => <label key={x.id} className="check"><input type="checkbox" checked={!!on?.includes(x.id)} onChange={() => flip(x.id)} /> {x.name}</label>)}</div></fieldset>
  );
  return (
    <form className="card builder" aria-busy={busy} onSubmit={(e) => { e.preventDefault(); go(() => router.push(builderHref(c, report?.id))); }}>
      <div className="fields">
        <label>{t('Report on')}
          <select value={c.source} onChange={(e) => setC(configFrom({ ...c, source: e.target.value as Source }))}>{SOURCES.filter((s) => money || s.key !== 'payments' || c.source === s.key).map((s) => <option key={s.key} value={s.key}>{t(s.label)}</option>)}</select>
        </label>
        <label>{t('What to count')}
          <select value={c.measure} onChange={(e) => put({ measure: e.target.value })}>{measures(c.source).map((m) => <option key={m.key} value={m.key}>{t(m.label)}</option>)}</select>
        </label>
        <label>{t('Split by')}
          <select value={d1} onChange={(e) => group(0, e.target.value)}><option value="">{t('Nothing')}</option>{split.map((d) => <option key={d.key} value={d.key}>{d.own ? d.label : t(d.label)}</option>)}</select>
        </label>
        <label>{t('Then by')}
          <select value={d2} disabled={!d1} onChange={(e) => group(1, e.target.value)}><option value="">{t('Nothing')}</option>{split.filter((d) => d.key !== d1).map((d) => <option key={d.key} value={d.key}>{d.own ? d.label : t(d.label)}</option>)}</select>
        </label>
        <label>{t('Time')}
          <select value={c.period} onChange={(e) => put({ period: e.target.value })}>{BUILDER_PERIODS.map((p) => <option key={p.key} value={p.key}>{t(p.label)}</option>)}</select>
        </label>
      </div>
      <label className="check"><input type="checkbox" checked={c.prev_year} onChange={(e) => put({ prev_year: e.target.checked })} /> {t('Also show the same time a year before')}</label>
      <details>
        <summary>{count ? t('Filters ({0})', count) : t('Filters')}</summary>
        {(Object.keys(names) as (keyof Lists)[]).map((k) => ticks(names[k], lists[k], c.filters[k], (id) => put({ filters: { ...c.filters, [k]: pick(c.filters[k], id) } })))}
        {own.filter((f) => fits(f.dim, c.source)).map((f) => ticks(
          (bangla && f.label_bn) || f.label_en,
          f.type === 'yes_no' ? [{ id: 'true', name: t('Yes') }, { id: 'false', name: t('No') }] : f.options.map((o) => ({ id: o.key, name: (bangla && o.label_bn) || o.label_en || o.key })),
          c.filters.fields?.[f.dim], (id) => put({ filters: { ...c.filters, fields: { ...c.filters.fields, [f.dim]: pick(c.filters.fields?.[f.dim], id) } } }),
        ))}
      </details>
      <div className="form-end">
        <button className="btn" disabled={busy}>{busy ? t('Working…') : t('Show the report')}</button>
        <SaveReport report={report} share={share} busy={busy} shareLabel={t('Share with everyone who sees reports')} save={(id, name, shared) => saveReport({ id, name, config: c, shared })} href={(id) => builderHref(c, id)} />
      </div>
    </form>
  );
}
