'use client';

import { useT } from '@/components/console/Lang';

export function PrintButton() {
  const t = useT();
  return <button type="button" className="btn no-print" onClick={() => window.print()}>{t('Print')}</button>;
}
