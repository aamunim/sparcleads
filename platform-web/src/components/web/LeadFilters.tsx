'use client';

import { useState } from 'react';
import { Icon } from '@/components/console/Icon';
import { useT } from '@/components/console/Lang';
import { daysOf, moreInUse, type MoreFilter } from '@/lib/webLeadFilters';
import { COLS_COOKIE, COLUMNS, hrefWith, OWN, SORTS, type Query } from '@/lib/webLeads';
import { useGo } from './useGo';

type Option = { id: string; name: string };

/** One of the other filters. Those about a day also take two dates, used once both are given. */
function MorePick({ f, value, options, go }: { f: MoreFilter; value: string; options: Option[]; go: (change: Query) => void }) {
  const t = useT();
  const days = daysOf(value);
  const [open, setOpen] = useState(false);
  const [from, setFrom] = useState(days?.from ?? '');
  const [to, setTo] = useState(days?.to ?? '');
  const own = !!days || open;
  const use = (a: string, b: string) => { if (a && b) go({ [f.key]: `${a}..${b}` }); };
  return (
    <div className="stack">
      <label>{t(f.label)}
        <select
          value={own ? 'days' : value}
          onChange={(e) => {
            setOpen(e.target.value === 'days');
            if (e.target.value !== 'days') go({ [f.key]: e.target.value });
          }}
        >
          <option value="">{t('Any')}</option>
          {options.map((o) => <option key={o.id} value={o.id}>{o.name}</option>)}
          {f.days && <option value="days">{t('Choose dates')}</option>}
        </select>
      </label>
      {own && (
        <span className="row">
          <input type="date" aria-label={t('From')} value={from} onChange={(e) => { setFrom(e.target.value); use(e.target.value, to); }} />
          <input type="date" aria-label={t('To')} value={to} onChange={(e) => { setTo(e.target.value); use(from, e.target.value); }} />
        </span>
      )}
    </div>
  );
}

/** The search box and the pick lists over the table. A choice is applied at once and stays in the address. */
export function LeadFilters({ q, stages, sources, courses, people, columns: saved, sort, off, more, own }: {
  q: Query; stages: Option[]; sources: Option[]; courses: Option[]; people: Option[]; columns: string[]; sort: string;
  /** Switched off by an admin in Settings → Lead filters. */
  off: string[];
  more: { f: MoreFilter; options: Option[] }[];
  /** The institution's own fields, as columns. */
  own: Option[];
}) {
  const t = useT();
  const [columns, setColumns] = useState(saved);
  const { go, busy, refresh } = useGo(q, hrefWith);
  const pick = (key: string, label: string, options: Option[], setting: string) => (q[key] || !off.includes(setting)) && (
    <select aria-label={label} value={q[key] ?? ''} onChange={(e) => go({ [key]: e.target.value })}>
      <option value="">{label}</option>
      {options.map((o) => <option key={o.id} value={o.id}>{o.name}</option>)}
    </select>
  );
  const all: Option[] = [...COLUMNS.map((c) => ({ id: c.key, name: t(c.label) })), ...own.map((x) => ({ id: OWN + x.id, name: x.name }))];
  const used = moreInUse(q);
  const said = (f: MoreFilter) => {
    const d = daysOf(q[f.key]);
    return d ? `${d.from} – ${d.to}` : more.find((x) => x.f.key === f.key)?.options.find((o) => o.id === q[f.key])?.name ?? '';
  };
  return (
    <div className="filters" aria-busy={busy}>
      <form
        className="search-field" role="search"
        onSubmit={(e) => {
          e.preventDefault();
          const f = new FormData(e.currentTarget);
          go({ q: String(f.get('q') ?? '').trim(), notes: f.get('notes') ? '1' : '' });
        }}
      >
        <Icon name="search" size={16} />
        <input key={q.q ?? ''} name="q" type="search" defaultValue={q.q ?? ''} placeholder={t('Name, number, email or area')} aria-label={t('Search leads')} />
      </form>
      {q.q && (
        <label className="check"><input type="checkbox" checked={q.notes === '1'} onChange={(e) => go({ notes: e.target.checked ? '1' : '' })} /> {t('Notes too')}</label>
      )}
      {pick('stage', t('Stage'), stages, 'stage')}
      {pick('rating', t('Interest'), [{ id: 'hot', name: t('Hot') }, { id: 'warm', name: t('Warm') }, { id: 'cold', name: t('Cold') }, { id: 'none', name: t('Not set') }], 'rating')}
      {pick('course', t('Course'), courses, 'course')}
      {pick('source', t('Source'), sources, 'source')}
      {pick('who', t('With'), [{ id: 'none', name: t('Nobody') }, ...people], 'assigned_to')}
      <select aria-label={t('Sort')} value={sort} onChange={(e) => go({ sort: e.target.value })}>
        {SORTS.map((s) => <option key={s.key} value={s.key}>{t(s.label)}</option>)}
        {!SORTS.some((s) => s.key === sort) && <option value={sort}>{t('The view\'s order')}</option>}
      </select>
      <details className="menu">
        <summary className="btn secondary">{t('Columns')}</summary>
        <div className="card">
          {all.map((c) => (
            <label key={c.id} className="check">
              <input
                type="checkbox" checked={columns.includes(c.id)}
                onChange={(e) => {
                  const next = e.target.checked ? [...columns, c.id] : columns.filter((x) => x !== c.id);
                  setColumns(next);
                  document.cookie = `${COLS_COOKIE}=${next.join('.')}; path=/app; max-age=31536000; samesite=lax`;
                  refresh();
                }}
              />
              {c.name}
            </label>
          ))}
        </div>
      </details>
      {more.length > 0 && (
        <details className="more-filters">
          <summary className="btn secondary">{used.length ? t('More filters ({0})', used.length) : t('More filters')}</summary>
          <div className="card">
            {more.map(({ f, options }) => <MorePick key={`${f.key}:${q[f.key] ?? ''}`} f={f} value={q[f.key] ?? ''} options={options} go={go} />)}
          </div>
        </details>
      )}
      {used.map((f) => (
        <button key={f.key} type="button" className="chip on" aria-label={t('Take off: {0}', t(f.label))} onClick={() => go({ [f.key]: '' })}>
          {t(f.label)}: {said(f)} <Icon name="close" size={14} />
        </button>
      ))}
    </div>
  );
}
