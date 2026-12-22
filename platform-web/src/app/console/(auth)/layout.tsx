import type { ReactNode } from 'react';
import '../console.css';
import { getLang, getT } from '@/lib/consoleLang';
import { LangProvider, LangSwitch } from '@/components/console/Lang';

// Sign-in and two-step pages: a centred card in the console's look (D222).
export default async function AuthLayout({ children }: { children: ReactNode }) {
  const t = await getT();
  const lang = await getLang();
  return (
    <LangProvider lang={lang}><div className="console auth" lang={lang}>
      <div style={{ width: '100%', maxWidth: 420, display: 'flex', flexDirection: 'column', gap: 16 }}>
        <div className="brand" style={{ justifyContent: 'center' }}>
          <span className="brand-mark">S</span>
          <span><b>{t('SparcLeads')}</b><small>{t('Platform console')}</small></span>
        </div>
        {children}
        <div style={{ textAlign: 'center' }}><LangSwitch /></div>
      </div>
    </div></LangProvider>
  );
}
