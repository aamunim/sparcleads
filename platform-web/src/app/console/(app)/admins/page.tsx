import { dhakaTime } from '@/lib/console';
import { serverSupabase } from '@/lib/supabase/server';
import { removeAdmin, setAdmin } from './actions';

type Admin = { user_id: string; email: string; name: string | null; role: string; since: string; last_sign_in_at: string | null; me: boolean };

const ROLES: Record<string, string> = {
  owner: 'Platform owner (everything)',
  billing: 'Billing (billing, plans, read institutions)',
  support: 'Support (support access, inbox, read institutions)',
  engineer: 'Engineer (flags, health, inbox, read institutions)',
  read_only: 'Read-only',
};

// Platform admins and roles (§8.4.10).
export default async function Admins({ searchParams }: { searchParams: Promise<{ msg?: string }> }) {
  const { msg } = await searchParams;
  const supabase = await serverSupabase();
  const { data, error } = await supabase!.rpc('platform_admins_list');
  if (error) return <main><p role="alert" className="error">{error.message}</p></main>;
  const admins = (data ?? []) as unknown as Admin[];
  return (
    <main className="wide">
      <h1>Platform admins</h1>
      {msg && <p role="status">{msg}</p>}
      <table>
        <thead><tr><th>Person</th><th>Role</th><th>Since</th><th>Last sign-in</th><th></th></tr></thead>
        <tbody>
          {admins.map((a) => (
            <tr key={a.user_id}>
              <td>{a.name ?? '—'}<div className="muted">{a.email}{a.me ? ' · you' : ''}</div></td>
              <td>{ROLES[a.role] ?? a.role}</td>
              <td>{dhakaTime(a.since)}</td>
              <td>{dhakaTime(a.last_sign_in_at) || '—'}</td>
              <td>
                {!a.me && (
                  <form action={removeAdmin}><input type="hidden" name="user" value={a.user_id} /><button type="submit">Remove</button></form>
                )}
              </td>
            </tr>
          ))}
        </tbody>
      </table>
      <h2>Add or change an admin</h2>
      <p className="muted">They need an account first (they sign up on the console sign-in page). You can&apos;t change your own role, and the last Platform owner stays.</p>
      <form action={setAdmin} className="stack">
        <label>Email<input type="email" name="email" required /></label>
        <label>Name<input name="name" maxLength={120} /></label>
        <label>Role
          <select name="role" defaultValue="read_only">
            {Object.entries(ROLES).map(([k, v]) => <option key={k} value={k}>{v}</option>)}
          </select>
        </label>
        <button type="submit">Save</button>
      </form>
    </main>
  );
}
