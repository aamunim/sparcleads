import { redirect } from 'next/navigation';
import type { ReactNode } from 'react';
import { Shell } from '@/components/console/Shell';
import { serverSupabase } from '@/lib/supabase/server';
import '../console.css';
import { getLang, getT } from '@/lib/consoleLang';
import { LangProvider } from '@/components/console/Lang';

export const dynamic = 'force-dynamic';

async function signOut() {
  'use server';
  const supabase = await serverSupabase();
  await supabase?.auth.signOut();
  redirect('/console/login');
}

// Every console page: signed in, two-step sign-in done, and platform staff (§8.4.1). The frame is D222.
export default async function ConsoleLayout({ children }: { children: ReactNode }) {
  const t = await getT();
  const supabase = await serverSupabase();
  if (!supabase) return <div className="console auth"><main><p>{t('This deployment has no Supabase settings yet.')}</p></main></div>;
  const { data: { user } } = await supabase.auth.getUser();
  if (!user) redirect('/console/login');
  const { data: aal } = await supabase.auth.mfa.getAuthenticatorAssuranceLevel();
  if (aal?.currentLevel !== 'aal2') redirect('/console/mfa');
  const { data: me } = await supabase.rpc('platform_whoami');
  if (!me?.is_staff) {
    return (
      <div className="console auth">
        <main>
          <h1>{t('No platform access')}</h1>
          <p className="muted">{t('This account is not platform staff.')}</p>
          <form action={signOut}><button type="submit" className="secondary">{t('Sign out')}</button></form>
        </main>
      </div>
    );
  }
  // Sidebar counts; a missing permission just shows no count.
  const [{ data: unread }, { data: dels }, { data: accounts }] = await Promise.all([
    supabase.rpc('platform_support_unread'),
    supabase.rpc('platform_delete_requests'),
    supabase.rpc('platform_account_deletions'),
  ]);
  const waiting = ((dels ?? []) as unknown as { state: string; mine: boolean }[]).filter((d) => d.state === 'pending' && !d.mine).length
    + ((accounts ?? []) as unknown as { status: string }[]).filter((a) => a.status === 'open').length;
  const lang = await getLang();
  return (
    <LangProvider lang={lang}><div className="console" lang={lang}>
      <Shell email={user.email ?? ''} role={String(me.role ?? '')} badges={{ support: Number(unread) || 0, deletions: waiting }} signOut={signOut}>
        {children}
      </Shell>
    </div></LangProvider>
  );
}
