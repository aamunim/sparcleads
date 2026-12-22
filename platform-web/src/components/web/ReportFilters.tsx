'use client';

import { useT } from '@/components/console/Lang';
import type { Query } from '@/lib/webLeads';
import { reportsHref } from '@/lib/webReports';
import { useGo } from './useGo';

type Option = { id: string; name: string };

export function ReportFilters({ q, from, to, today, people, courses }: { q: Query; from: string; to: string; today: string; people: Option[]; courses: Option[] }) {
  const t = useT();
  const { go, busy } = useGo(q, reportsHref);
  return (
    <form
      className="filters" aria-busy={busy}
      onSubmit={(e) => {
        e.preventDefault();
        const f = new FormData(e.currentTarget);
        go({ from: String(f.get('from')), to: String(f.get('to')) });
      }}
    >
      <label className="date">{t('From')} <input key={`f${from}`} type="date" name="from" defaultValue={from} max={today} required /></label>
      <label className="date">{t('To')} <input key={`t${to}`} type="date" name="to" defaultValue={to} max={today} required /></label>
      <button className="btn secondary small">{t('Show')}</button>
      {people.length > 1 && (
        <select aria-label={t('Person')} value={q.person ?? ''} onChange={(e) => go({ person: e.target.value })}>
          <option value="">{t('The whole team')}</option>
          {people.map((p) => <option key={p.id} value={p.id}>{p.name}</option>)}
        </select>
      )}
      <select aria-label={t('Course')} value={q.course ?? ''} onChange={(e) => go({ course: e.target.value })}>
        <option value="">{t('All courses')}</option>
        {courses.map((c) => <option key={c.id} value={c.id}>{c.name}</option>)}
      </select>
    </form>
  );
}
