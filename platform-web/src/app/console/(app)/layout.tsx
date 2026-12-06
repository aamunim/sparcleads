import Link from 'next/link';
import { redirect } from 'next/navigation';
import type { ReactNode } from 'react';
import { serverSupabase } from '@/lib/supabase/server';

export const dynamic = 'force-dynamic';

// Every console page: signed in, two-step sign-in done, and platform staff (§8.4.1).
export default async function ConsoleLayout({ children }: { children: ReactNode }) {
  const supabase = await serverSupabase();
  if (!supabase) return <main><p>This deployment has no Supabase settings yet.</p></main>;
  const { data: { user } } = await supabase.auth.getUser();
  if (!user) redirect('/console/login');
  const { data: aal } = await supabase.auth.mfa.getAuthenticatorAssuranceLevel();
  if (aal?.currentLevel !== 'aal2') redirect('/console/mfa');
  const { data: me } = await supabase.rpc('platform_whoami');
  if (!me?.is_staff) {
    return (
      <main>
        <h1>No platform access</h1>
        <p>This account is not platform staff.</p>
      </main>
    );
  }
  const { data: unread } = await supabase.rpc('platform_support_unread');
  return (
    <div className="console">
      <nav>
        <Link href="/console/dashboard">Dashboard</Link>
        <Link href="/console">Institutions</Link>
        <Link href="/console/new">Create institution</Link>
        <Link href="/console/packs">Packs</Link>
        <Link href="/console/plans">Plans</Link>
        <Link href="/console/billing">Billing</Link>
        <Link href="/console/flags">Flags</Link>
        <Link href="/console/support">Support{unread ? ` (${unread})` : ''}</Link>
        <Link href="/console/crashes">Crashes</Link>
        <Link href="/console/announcements">Announcements</Link>
        <Link href="/console/audit">Audit log</Link>
        <Link href="/console/deletions">Deletions</Link>
        <Link href="/console/admins">Admins</Link>
        <Link href="/console/settings">Settings</Link>
        <span className="muted">{user.email} · {me.role}</span>
      </nav>
      {children}
    </div>
  );
}
