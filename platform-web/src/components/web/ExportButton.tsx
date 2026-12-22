'use client';

import { useState } from 'react';
import { Icon } from '@/components/console/Icon';
import { useT } from '@/components/console/Lang';

/** Fetches the file, so that an error shows here and not on an empty page. */
export function ExportButton({ href }: { href: string }) {
  const t = useT();
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const get = async () => {
    setBusy(true);
    setError(null);
    try {
      const r = await fetch(href, { cache: 'no-store' });
      if (!r.ok || !r.headers.get('content-type')?.startsWith('text/csv')) { setError(r.ok ? t('The file could not be made.') : await r.text()); return; }
      const url = URL.createObjectURL(await r.blob());
      const a = Object.assign(document.createElement('a'), { href: url, download: /filename="([^"]+)"/.exec(r.headers.get('content-disposition') ?? '')?.[1] ?? 'leads.csv' });
      a.click();
      setTimeout(() => URL.revokeObjectURL(url), 10_000);
    } catch { setError(t('That did not reach the server. Check the internet and try again.')); } finally { setBusy(false); }
  };
  return (
    <>
      <button type="button" className="secondary" disabled={busy} onClick={get}><Icon name="download" size={16} /> {busy ? t('Making the file…') : t('Download')}</button>
      {error && <p role="alert" className="error" style={{ flexBasis: '100%', margin: 0 }}>{error}</p>}
    </>
  );
}
