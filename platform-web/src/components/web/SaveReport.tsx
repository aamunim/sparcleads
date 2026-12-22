'use client';

import { useRouter } from 'next/navigation';
import { useState, useTransition } from 'react';
import { deleteReport } from '@/app/app/(in)/reports/builder/actions';
import { useT } from '@/components/console/Lang';

export type Kept = { id: string; name: string; shared: boolean; mine: boolean } | null;

/** Save, save as new, share and delete, for both kinds of saved reports. */
export function SaveReport({ report, share, busy: outside, shareLabel, save, href }: {
  report: Kept; share: boolean; busy: boolean; shareLabel: string;
  save: (id: string | null, name: string, shared: boolean) => Promise<{ id: string } | { error: string }>; href: (id: string | null) => string;
}) {
  const t = useT();
  const router = useRouter();
  const [name, setName] = useState(report?.name ?? '');
  const [shared, setShared] = useState(report?.shared ?? false);
  const [said, setSaid] = useState<{ text: string; bad: boolean } | null>(null);
  const [working, go] = useTransition();
  const busy = outside || working;
  const call = (work: () => Promise<void>) => { setSaid(null); go(async () => { try { await work(); } catch { setSaid({ bad: true, text: t('That did not reach the server. Check the internet and try again.') }); } }); };
  const keep = (id: string | null) => call(async () => {
    const r = await save(id, name, shared);
    if ('error' in r) { setSaid({ bad: true, text: r.error }); return; }
    setSaid({ bad: false, text: t('Report saved.') });
    router.replace(href(r.id));
  });
  return (
    <>
      <details className="act">
        <summary className="btn secondary">{t('Save')}</summary>
        <div className="stack">
          <label>{t('Name of the report')}<input value={name} maxLength={80} onChange={(e) => setName(e.target.value)} /></label>
          {share && <label className="check"><input type="checkbox" checked={shared} onChange={(e) => setShared(e.target.checked)} /> {shareLabel}</label>}
          <span className="row">
            <button type="button" disabled={busy || !name.trim()} onClick={() => keep(report?.mine ? report.id : null)}>{report?.mine ? t('Save the changes') : t('Save')}</button>
            {report?.mine && <button type="button" className="secondary" disabled={busy || !name.trim()} onClick={() => keep(null)}>{t('Save as new')}</button>}
            {report?.mine && (
              <button type="button" className="danger" disabled={busy} onClick={() => {
                if (!window.confirm(t('Delete this saved report?'))) return;
                call(async () => { const r = await deleteReport(report.id); if (r) { setSaid({ bad: true, text: r.error }); return; } router.replace(href(null)); });
              }}>{t('Delete')}</button>
            )}
          </span>
        </div>
      </details>
      {said && <p role={said.bad ? 'alert' : 'status'} className={said.bad ? 'error' : 'muted'} style={{ margin: 0 }}>{said.text}</p>}
    </>
  );
}
