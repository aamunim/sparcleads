import { dhakaTime } from '@/lib/console';
import { decideAccountDeletion } from './actions';

export type AccountRequest = {
  id: string;
  name: string;
  contact: string;
  note: string | null;
  status: 'open' | 'deleted' | 'rejected';
  created_at: string;
  decided_at: string | null;
  decision_note: string | null;
  account: { name: string | null; email: string | null; phone: string | null } | null;
  institutions: string[];
};

// Account deletion asked from the public page (§1.10, D300). Check who is asking before deleting.
export function AccountRequests({ rows, error }: { rows: AccountRequest[]; error?: string }) {
  return (
    <>
      <h2>Account deletion requests</h2>
      <p className="muted">
        People who could not sign in asked from /delete-account. First check that the request really comes from the
        account&apos;s owner (write to or call the email or phone on the account), then write how you checked.
      </p>
      {error && <p role="alert" className="error">{error}</p>}
      {!error && rows.length === 0 && <p>No requests.</p>}
      {rows.length > 0 && (
        <div className="table-wrap"><table>
          <thead>
            <tr><th>From</th><th>Account</th><th>Asked</th><th>State</th><th /></tr>
          </thead>
          <tbody>
            {rows.map((r) => (
              <tr key={r.id}>
                <td>{r.name}<div className="muted">{r.contact}</div>{r.note && <div>{r.note}</div>}</td>
                <td>
                  {r.account ? (
                    <>
                      {r.account.name}
                      <div className="muted">{[r.account.email, r.account.phone].filter(Boolean).join(' · ')}</div>
                      {r.institutions.length > 0 && <div className="muted">{r.institutions.join(', ')}</div>}
                    </>
                  ) : r.status === 'open' ? (
                    <span className="muted">No single account has this email or phone</span>
                  ) : (
                    '—'
                  )}
                </td>
                <td>{dhakaTime(r.created_at)}</td>
                <td>
                  {r.status}
                  {r.decided_at && <div className="muted">{dhakaTime(r.decided_at)}{r.decision_note ? ` · ${r.decision_note}` : ''}</div>}
                </td>
                <td>
                  {r.status === 'open' && (
                    <form action={decideAccountDeletion} className="row">
                      <input type="hidden" name="request" value={r.id} />
                      <input name="note" placeholder="How you checked" maxLength={500} />
                      {r.account && <button type="submit" name="decision" value="delete" className="danger">Delete account</button>}
                      <button type="submit" name="decision" value="reject">Close</button>
                    </form>
                  )}
                </td>
              </tr>
            ))}
          </tbody>
        </table></div>
      )}
    </>
  );
}
