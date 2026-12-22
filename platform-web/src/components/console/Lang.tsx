'use client';

import { useRouter } from 'next/navigation';
import { createContext, useContext, useMemo, useTransition, type ReactNode } from 'react';
import { LANG_COOKIE, makeT, type Lang, type T } from '@/lib/consoleText';

const LangContext = createContext<Lang>('en');

export function LangProvider({ lang, children }: { lang: Lang; children: ReactNode }) {
  return <LangContext.Provider value={lang}>{children}</LangContext.Provider>;
}

export function useT(): T {
  const lang = useContext(LangContext);
  return useMemo(() => makeT(lang), [lang]);
}

/** One press changes the language of the whole console, for this browser. */
export function LangSwitch() {
  const lang = useContext(LangContext);
  const router = useRouter();
  const [busy, start] = useTransition();
  const next: Lang = lang === 'bn' ? 'en' : 'bn';
  return (
    <button
      type="button" className="ghost small" disabled={busy} lang={next}
      onClick={() => {
        document.cookie = `${LANG_COOKIE}=${next}; path=/console; max-age=31536000; samesite=lax`;
        start(() => router.refresh());
      }}
    >
      {next === 'bn' ? 'বাংলা' : 'English'}
    </button>
  );
}
