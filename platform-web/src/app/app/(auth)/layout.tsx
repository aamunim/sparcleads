import type { Metadata } from 'next';
import type { ReactNode } from 'react';
import '../../console/console.css';
import { LangProvider, LangSwitch } from '@/components/console/Lang';
import { getPlainT, getWebLang, getWebTheme } from '@/lib/webSession';

export const metadata: Metadata = { title: 'Admission Tracker' };
export const dynamic = 'force-dynamic';

// Sign-in, code, password and institution choice: a centred card (D338).
export default async function WebAuthLayout({ children }: { children: ReactNode }) {
  const t = await getPlainT();
  const lang = await getWebLang();
  return (
    <LangProvider lang={lang} path="/app"><div className="console auth" data-theme={await getWebTheme()} lang={lang}>
      <div style={{ width: '100%', maxWidth: 420, display: 'flex', flexDirection: 'column', gap: 16 }}>
        <div className="brand" style={{ justifyContent: 'center' }}>
          <span className="brand-mark">A</span>
          <span><b>{t('Admission Tracker')}</b><small>{t('For your institution')}</small></span>
        </div>
        {children}
        <div style={{ textAlign: 'center' }}><LangSwitch /></div>
      </div>
    </div></LangProvider>
  );
}
