import { redirect } from 'next/navigation';
import type { ReactNode } from 'react';
import { Shell } from '@/components/console/Shell';
import { serverSupabase } from '@/lib/supabase/server';
import '../console.css';

export const dynamic = 'force-dynamic';

async function signOut() {
  'use server';
  const supabase = await serverSupabase();
  await supabase?.auth.signOut();
  redirect('/console/login');
}

// Every console page: signed in, two-step sign-in done, and platform staff (§8.4.1). The frame is D222.
export default async function ConsoleLayout({ children }: { children: ReactNode }) {
  const supabase = await serverSupabase();
  if (!supabase) return <div className="console auth"><main><p>This deployment has no Supabase settings yet.</p></main></div>;
  const { data: { user } } = await supabase.auth.getUser();
  if (!user) redirect('/console/login');
  const { data: aal } = await supabase.auth.mfa.getAuthenticatorAssuranceLevel();
  if (aal?.currentLevel !== 'aal2') redirect('/console/mfa');
  const { data: me } = await supabase.rpc('platform_whoami');
  if (!me?.is_staff) {
    return (
      <div className="console auth">
        <main>
          <h1>No platform access</h1>
          <p className="muted">This account is not platform staff.</p>
          <form action={signOut}><button type="submit" className="secondary">Sign out</button></form>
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
  return (
    <div className="console">
      <Shell email={user.email ?? ''} role={String(me.role ?? '')} badges={{ support: Number(unread) || 0, deletions: waiting }} signOut={signOut}>
        {children}
      </Shell>
    </div>
  );
}
