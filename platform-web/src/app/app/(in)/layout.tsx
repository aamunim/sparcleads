import type { Metadata } from 'next';
import type { ReactNode } from 'react';
import '../../console/console.css';
import { LangProvider } from '@/components/console/Lang';
import { WebShell } from '@/components/web/WebShell';
import { inBangla } from '@/lib/web';
import { getWebLang, getWebT, getWebTheme, webState, webWords } from '@/lib/webSession';
import { signOut } from '../actions';

export const metadata: Metadata = { title: 'Admission Tracker' };
export const dynamic = 'force-dynamic';

// Every page of the institutions' website (§9.1): signed in, second step done, and the website open for this person.
export default async function WebLayout({ children }: { children: ReactNode }) {
  const t = await getWebT();
  const lang = await getWebLang();
  const state = await webState();
  const theme = await getWebTheme();
  const words = state.kind === 'in' ? await webWords() : null;
  if (state.kind !== 'in') {
    return (
      <LangProvider lang={lang} path="/app" words={words}><div className="console auth" data-theme={theme} lang={lang}>
        <main>
          {state.kind === 'closed' ? (
            <>
              <h1>{t('The website is not open for you')}</h1>
              <p>{state.addOn
                ? t('An admin of {0} can open it in the app: Settings → Team → Web access.', state.name)
                : t('{0} does not have the website yet. You can keep using the app.', state.name)}</p>
              {state.more && <p><a href="/app/choose">{t('Another institution')}</a></p>}
            </>
          ) : <p role="alert" className="error">{t(state.kind === 'error' ? state.message : 'This deployment has no Supabase settings yet.')}</p>}
          <form action={signOut}><button type="submit" className="secondary">{t('Sign out')}</button></form>
        </main>
      </div></LangProvider>
    );
  }
  return (
    <LangProvider lang={lang} path="/app" words={words}><div className="console" data-theme={theme} lang={lang}>
      <WebShell theme={theme}
        institution={inBangla(state.member, lang)} person={state.boot.profile.full_name ?? ''} email={state.email}
        more={state.more} allowed={{ students: state.students, discounts: state.discounts, reports: state.reports }} signOut={signOut}
      >
        {children}
      </WebShell>
    </div></LangProvider>
  );
}
