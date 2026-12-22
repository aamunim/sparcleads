'use client';

import { Icon } from '@/components/console/Icon';
import { useT } from '@/components/console/Lang';
import { toCsv } from '@/lib/webExport';

/** Saves a table that is already on the page. */
export function CsvButton({ rows, name }: { rows: unknown[][]; name: string }) {
  const t = useT();
  const save = () => {
    const url = URL.createObjectURL(new Blob([toCsv(rows)], { type: 'text/csv;charset=utf-8' }));
    Object.assign(document.createElement('a'), { href: url, download: name }).click();
    setTimeout(() => URL.revokeObjectURL(url), 10_000);
  };
  return <button type="button" className="secondary" onClick={save}><Icon name="download" size={16} /> {t('Download')}</button>;
}
