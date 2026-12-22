'use client';

import { useRouter } from 'next/navigation';
import { useState, useTransition } from 'react';
import { Icon } from '@/components/console/Icon';
import { useT } from '@/components/console/Lang';
import { COLS_COOKIE, COLUMNS, hrefWith, SORTS, type Query } from '@/lib/webLeads';

type Option = { id: string; name: string };

/** The search box and the pick lists over the table. A choice is applied at once and stays in the address. */
export function LeadFilters({ q, stages, sources, courses, people, columns: saved, sort }: {
  q: Query; stages: Option[]; sources: Option[]; courses: Option[]; people: Option[]; columns: string[]; sort: string;
}) {
  const t = useT();
  const router = useRouter();
  const [busy, start] = useTransition();
  const [columns, setColumns] = useState(saved);
  const go = (change: Query) => start(() => router.push(hrefWith(q, change)));
  const pick = (key: string, label: string, options: Option[]) => (
    <select aria-label={label} value={q[key] ?? ''} onChange={(e) => go({ [key]: e.target.value })}>
      <option value="">{label}</option>
      {options.map((o) => <option key={o.id} value={o.id}>{o.name}</option>)}
    </select>
  );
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
      {pick('stage', t('Stage'), stages)}
      {pick('rating', t('Interest'), [{ id: 'hot', name: t('Hot') }, { id: 'warm', name: t('Warm') }, { id: 'cold', name: t('Cold') }, { id: 'none', name: t('Not set') }])}
      {pick('course', t('Course'), courses)}
      {pick('source', t('Source'), sources)}
      {pick('who', t('With'), [{ id: 'none', name: t('Nobody') }, ...people])}
      <select aria-label={t('Sort')} value={sort} onChange={(e) => go({ sort: e.target.value })}>
        {SORTS.map((s) => <option key={s.key} value={s.key}>{t(s.label)}</option>)}
        {!SORTS.some((s) => s.key === sort) && <option value={sort}>{t('The view\'s order')}</option>}
      </select>
      <details className="menu">
        <summary className="btn secondary">{t('Columns')}</summary>
        <div className="card">
          {COLUMNS.map((c) => (
            <label key={c.key} className="check">
              <input
                type="checkbox" checked={columns.includes(c.key)}
                onChange={(e) => {
                  const next = e.target.checked ? [...columns, c.key] : columns.filter((x) => x !== c.key);
                  setColumns(next);
                  document.cookie = `${COLS_COOKIE}=${next.join('.')}; path=/app; max-age=31536000; samesite=lax`;
                  start(() => router.refresh());
                }}
              />
              {t(c.label)}
            </label>
          ))}
        </div>
      </details>
    </div>
  );
}
