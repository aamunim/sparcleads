import { dhakaTime } from '@/lib/console';
import { serverSupabase } from '@/lib/supabase/server';
import { decideDelete } from './actions';

type Req = {
  id: string;
  institution_id: string;
  institution: string | null;
  reason: string;
  state: string;
  requested_by: string | null;
  mine: boolean;
  requested_at: string;
  expires_at: string;
  decided_by: string | null;
  decided_at: string | null;
  decision_note: string | null;
};

// Delete requests (§8.4.5): a second platform admin with platform.delete approves or rejects within 48 hours.
export default async function Deletions({ searchParams }: { searchParams: Promise<{ msg?: string }> }) {
  const { msg } = await searchParams;
  const supabase = await serverSupabase();
  const { data, error } = await supabase!.rpc('platform_delete_requests');
  if (error) return <main><p role="alert" className="error">{error.message}</p></main>;
  const rows = (data ?? []) as unknown as Req[];
  return (
    <main className="wide">
      <h1>Delete requests</h1>
      {msg && <p role="status">{msg}</p>}
      <p className="muted">
        Deleting at once needs two platform admins. Ask from the institution&apos;s page; someone else approves here. Approving deletes
        everything at once and can&apos;t be undone.
      </p>
      {rows.length === 0 ? (
        <p>No requests.</p>
      ) : (
        <table>
          <thead>
            <tr><th>Institution</th><th>Reason</th><th>Asked</th><th>State</th><th /></tr>
          </thead>
          <tbody>
            {rows.map((r) => (
              <tr key={r.id}>
                <td><a href={`/console/institutions/${r.institution_id}`}>{r.institution ?? r.institution_id}</a></td>
                <td>{r.reason}</td>
                <td>{r.requested_by} · {dhakaTime(r.requested_at)}</td>
                <td>
                  {r.state}
                  {r.state === 'pending' && <div className="muted">until {dhakaTime(r.expires_at)}</div>}
                  {r.decided_by && <div className="muted">{r.decided_by} · {dhakaTime(r.decided_at)}{r.decision_note ? ` · ${r.decision_note}` : ''}</div>}
                </td>
                <td>
                  {r.state === 'pending' && (
                    <form action={decideDelete} className="row">
                      <input type="hidden" name="request" value={r.id} />
                      <input name="note" placeholder="Note" maxLength={500} />
                      {!r.mine && <button type="submit" name="decision" value="approve" className="danger">Approve and delete</button>}
                      <button type="submit" name="decision" value="reject">{r.mine ? 'Cancel' : 'Reject'}</button>
                    </form>
                  )}
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      )}
    </main>
  );
}
