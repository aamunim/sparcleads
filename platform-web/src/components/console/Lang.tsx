'use client';

import { useRouter } from 'next/navigation';
import { createContext, useContext, useMemo, useTransition, type ReactNode } from 'react';
import { LANG_COOKIE, makeT, type Lang, type T } from '@/lib/consoleText';

const LangContext = createContext<Lang>('en');
const PathContext = createContext('/console');

/** `path`: the part of the site that remembers this choice (the console, or the institutions' website). */
export function LangProvider({ lang, path = '/console', children }: { lang: Lang; path?: string; children: ReactNode }) {
  return <PathContext.Provider value={path}><LangContext.Provider value={lang}>{children}</LangContext.Provider></PathContext.Provider>;
}

export function useLang(): Lang {
  return useContext(LangContext);
}

export function useT(): T {
  const lang = useContext(LangContext);
  return useMemo(() => makeT(lang), [lang]);
}

/** One press changes the language of the whole site part, for this browser. */
export function LangSwitch() {
  const lang = useContext(LangContext);
  const path = useContext(PathContext);
  const router = useRouter();
  const [busy, start] = useTransition();
  const next: Lang = lang === 'bn' ? 'en' : 'bn';
  return (
    <button
      type="button" className="ghost small" disabled={busy} lang={next}
      onClick={() => {
        document.cookie = `${LANG_COOKIE}=${next}; path=${path}; max-age=31536000; samesite=lax`;
        start(() => router.refresh());
      }}
    >
      {next === 'bn' ? 'বাংলা' : 'English'}
    </button>
  );
}
