import { dhakaTime } from '@/lib/console';
import { serverSupabase } from '@/lib/supabase/server';
import { ErrorNote, PageHeader } from '@/components/console/ui';
import { removeAdmin, setAdmin } from './actions';
import { getT } from '@/lib/consoleLang';

type Admin = { user_id: string; email: string; name: string | null; role: string; since: string; last_sign_in_at: string | null; me: boolean };

const ROLES: Record<string, string> = {
  owner: 'Platform owner (everything)',
  billing: 'Billing (billing, plans, read institutions)',
  support: 'Support (support access, inbox, read institutions)',
  engineer: 'Engineer (flags, health, inbox, read institutions)',
  read_only: 'Read-only',
};

// Platform admins and roles (§8.4.10).
export default async function Admins() {
  const t = await getT();
  const supabase = await serverSupabase();
  const { data, error } = await supabase!.rpc('platform_admins_list');
  if (error) return <ErrorNote message={error.message} />;
  const admins = (data ?? []) as unknown as Admin[];
  return (
    <main>
      <PageHeader title={t('Platform admins')} />
      <div className="table-wrap"><table>
        <thead><tr><th>{t('Person')}</th><th>{t('Role')}</th><th>{t('Since')}</th><th>{t('Last sign-in')}</th><th></th></tr></thead>
        <tbody>
          {admins.map((a) => (
            <tr key={a.user_id}>
              <td>{a.name ?? '—'}<div className="muted">{a.email}{a.me ? t(' · you') : ''}</div></td>
              <td>{t(ROLES[a.role] ?? a.role)}</td>
              <td>{dhakaTime(a.since)}</td>
              <td>{dhakaTime(a.last_sign_in_at) || '—'}</td>
              <td>
                {!a.me && (
                  <form action={removeAdmin}><input type="hidden" name="user" value={a.user_id} /><button type="submit">{t('Remove')}</button></form>
                )}
              </td>
            </tr>
          ))}
        </tbody>
      </table></div>
      <h2>{t('Add or change an admin')}</h2>
      <p className="muted">{t('They need an account first (they sign up on the console sign-in page). You can\'t change your own role, and the last Platform owner stays.')}</p>
      <form action={setAdmin} className="stack">
        <label>{t('Email')}<input type="email" name="email" required /></label>
        <label>{t('Name')}<input name="name" maxLength={120} /></label>
        <label>{t('Role')}
          <select name="role" defaultValue="read_only">
            {Object.entries(ROLES).map(([k, v]) => <option key={k} value={k}>{t(v)}</option>)}
          </select>
        </label>
        <button type="submit">{t('Save')}</button>
      </form>
    </main>
  );
}
