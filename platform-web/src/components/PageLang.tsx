'use client';

import { useRouter } from 'next/navigation';
import { createContext, useContext, type ReactNode } from 'react';
import { PAGE_LANG, say, type PageLang, type Say } from '@/lib/pageLang';

const Ctx = createContext<PageLang>('bn');

export const usePageLang = () => useContext(Ctx);
export const useSay = (): Say => say(useContext(Ctx));
export function PageLangProvider({ lang, children }: { lang: PageLang; children: ReactNode }) {
  return <Ctx.Provider value={lang}>{children}</Ctx.Provider>;
}

/** "English" on a Bangla page and the other way round; kept in this browser for a year. */
export function PageLangSwitch({ style }: { style?: React.CSSProperties }) {
  const router = useRouter();
  const to: PageLang = usePageLang() === 'en' ? 'bn' : 'en';
  return (
    <button
      type="button"
      lang={to}
      style={{ border: 0, background: 'transparent', color: 'inherit', fontSize: 15, padding: '8px 4px', textDecoration: 'underline', ...style }}
      onClick={() => {
        document.cookie = `${PAGE_LANG}=${to}; path=/; max-age=31536000; samesite=lax`;
        router.refresh();
      }}
    >
      {to === 'en' ? 'English' : 'বাংলা'}
    </button>
  );
}
