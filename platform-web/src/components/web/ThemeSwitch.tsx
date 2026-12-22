'use client';

import { useRouter } from 'next/navigation';
import { useTransition } from 'react';
import { useT } from '@/components/console/Lang';
import { THEME_COOKIE, type Theme } from '@/lib/web';

/** Light, dark, or as the computer is set; for this browser. */
export function ThemeSwitch({ theme }: { theme: Theme }) {
  const t = useT();
  const router = useRouter();
  const [busy, start] = useTransition();
  return (
    <select
      className="theme" aria-label={t('Look')} defaultValue={theme} disabled={busy}
      onChange={(e) => {
        document.cookie = `${THEME_COOKIE}=${e.target.value}; path=/app; max-age=31536000; samesite=lax`;
        start(() => router.refresh());
      }}
    >
      <option value="auto">{t('As the computer')}</option><option value="light">{t('Light')}</option><option value="dark">{t('Dark')}</option>
    </select>
  );
}
