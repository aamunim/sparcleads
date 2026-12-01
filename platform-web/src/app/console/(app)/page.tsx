import Link from 'next/link';
import { statusLabel } from '@/lib/console';
import { serverSupabase } from '@/lib/supabase/server';

type Row = {
  id: string;
  slug: string;
  name: string;
  status: string;
  created_at: string;
  account_owner_email: string | null;
  active_members: number;
  pending_invites: number;
};

type Props = { searchParams: Promise<{ q?: string; status?: string }> };

// Institutions list (§8.4.3, first columns).
export default async function InstitutionsPage({ searchParams }: Props) {
  const { q, status } = await searchParams;
  const supabase = await serverSupabase();
  const { data, error } = await supabase!.rpc('platform_list_institutions', {
    p_search: q ?? null,
    p_status: status || null,
  });
  const rows = (data ?? []) as Row[];
  return (
    <main className="wide">
      <h1>Institutions</h1>
      <form className="row">
        <input name="q" defaultValue={q} placeholder="Name, short name or id" aria-label="Search" />
        <button type="submit">Search</button>
      </form>
      {error && <p role="alert" className="error">{error.message}</p>}
      {!error && rows.length === 0 && <p>Nothing here yet.</p>}
      {rows.length > 0 && (
        <table>
          <thead>
            <tr><th>Name</th><th>Status</th><th>Account owner</th><th>Members</th><th>Invites</th><th>Created</th></tr>
          </thead>
          <tbody>
            {rows.map((r) => (
              <tr key={r.id}>
                <td><Link href={`/console/institutions/${r.id}`}>{r.name}</Link><div className="muted">{r.slug}</div></td>
                <td>{statusLabel(r.status)}</td>
                <td>{r.account_owner_email ?? '—'}</td>
                <td>{r.active_members}</td>
                <td>{r.pending_invites}</td>
                <td>{new Date(r.created_at).toLocaleDateString('en-GB', { timeZone: 'Asia/Dhaka' })}</td>
              </tr>
            ))}
          </tbody>
        </table>
      )}
    </main>
  );
}
