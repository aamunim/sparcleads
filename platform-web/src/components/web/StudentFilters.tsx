'use client';

import { Icon } from '@/components/console/Icon';
import { useT } from '@/components/console/Lang';
import type { Query } from '@/lib/webLeads';
import { STUDENT_SORTS, studentsHref } from '@/lib/webStudents';
import { useGo } from './useGo';

type Option = { id: string; name: string };

export function StudentFilters({ q, years, year, courses, batches, sort, money }: {
  q: Query; years: Option[]; year: string | null; courses: Option[]; batches: Option[]; sort: string; money: boolean;
}) {
  const t = useT();
  const { go, busy } = useGo(q, studentsHref);
  return (
    <div className="filters" aria-busy={busy}>
      <form
        className="search-field" role="search"
        onSubmit={(e) => { e.preventDefault(); go({ q: String(new FormData(e.currentTarget).get('q') ?? '').trim() }); }}
      >
        <Icon name="search" size={16} />
        <input key={q.q ?? ''} name="q" type="search" defaultValue={q.q ?? ''} placeholder={t('Name, number, student ID or guardian')} aria-label={t('Search students')} />
      </form>
      {years.length > 1 && (
        <select aria-label={t('Year')} value={year ?? 'all'} onChange={(e) => go({ year: e.target.value })}>
          <option value="all">{t('All years')}</option>
          {years.map((y) => <option key={y.id} value={y.id}>{y.name}</option>)}
        </select>
      )}
      <select aria-label={t('Course')} value={q.course ?? ''} onChange={(e) => go({ course: e.target.value, batch: '' })}>
        <option value="">{t('Course')}</option>
        {courses.map((c) => <option key={c.id} value={c.id}>{c.name}</option>)}
      </select>
      {q.course && batches.length > 0 && (
        <select aria-label={t('Batch')} value={q.batch ?? ''} onChange={(e) => go({ batch: e.target.value })}>
          <option value="">{t('Batch')}</option>
          {batches.map((b) => <option key={b.id} value={b.id}>{b.name}</option>)}
        </select>
      )}
      <select aria-label={t('Sort')} value={sort} onChange={(e) => go({ sort: e.target.value })}>
        {STUDENT_SORTS.filter((s) => money || !s.money).map((s) => <option key={s.key} value={s.key}>{t(s.label)}</option>)}
      </select>
    </div>
  );
}
