import { canSuspend, statusLabel } from '@/lib/console';
import { serverSupabase } from '@/lib/supabase/server';
import { SuspendForm } from './SuspendForm';
import { savePack } from '../../packs/actions';

type Props = { params: Promise<{ id: string }>; searchParams: Promise<{ pack?: string }> };

type Detail = {
  institution: { id: string; name: string; slug: string; status: string; created_at: string };
  account_owner: { email: string; full_name: string | null } | null;
  members_by_role: Record<string, number>;
  pending_invites: { id: string; method: string; target: string | null; role_key: string; expires_at: string }[];
  history: { action: string; at: string; reason: string | null; by: string | null }[];
};

// Institution detail (§8.4.4, Overview and Members tabs): counts and names only, never lead data.
export default async function InstitutionPage({ params, searchParams }: Props) {
  const { id } = await params;
  const { pack } = await searchParams;
  const supabase = await serverSupabase();
  const { data, error } = await supabase!.rpc('platform_institution_detail', { p_id: id });
  if (error) return <main><p role="alert" className="error">{error.message}</p></main>;
  const d = data as Detail;
  const status = d.institution.status;
  return (
    <main className="wide">
      <h1>{d.institution.name}</h1>
      <p className="muted">{d.institution.slug} · {statusLabel(status)}</p>
      <h2>Account owner</h2>
      <p>{d.account_owner ? `${d.account_owner.full_name ?? ''} ${d.account_owner.email}` : 'Not joined yet'}</p>
      <h2>Members</h2>
      <ul>
        {Object.entries(d.members_by_role).map(([role, n]) => <li key={role}>{role}: {n}</li>)}
        {Object.keys(d.members_by_role).length === 0 && <li>No members yet</li>}
      </ul>
      <h2>Pending invites</h2>
      <ul>
        {d.pending_invites.map((v) => (
          <li key={v.id}>{v.role_key} · {v.target ?? 'link'} · until {new Date(v.expires_at).toLocaleDateString('en-GB', { timeZone: 'Asia/Dhaka' })}</li>
        ))}
        {d.pending_invites.length === 0 && <li>None</li>}
      </ul>
      {(canSuspend(status) || status === 'suspended') && (
        <>
          <h2>{status === 'suspended' ? 'Enable' : 'Suspend'}</h2>
          <SuspendForm id={d.institution.id} suspended={status === 'suspended'} />
        </>
      )}
      <h2>Save setup as a pack</h2>
      {pack && <p role="status">{pack}</p>}
      <form action={savePack} className="stack">
        <input type="hidden" name="institution" value={d.institution.id} />
        <label>Pack name<input name="name" required maxLength={80} placeholder="Private university (Dhaka)" /></label>
        <label>Note<input name="note" maxLength={500} /></label>
        <button type="submit">Save pack</button>
      </form>
      <h2>History</h2>
      <ul>
        {d.history.map((h, i) => (
          <li key={i}>{new Date(h.at).toLocaleString('en-GB', { timeZone: 'Asia/Dhaka' })} · {h.action} · {h.by ?? '—'}{h.reason ? ` · ${h.reason}` : ''}</li>
        ))}
        {d.history.length === 0 && <li>Nothing yet</li>}
      </ul>
    </main>
  );
}
