import { dhakaTime } from '@/lib/console';
import { serverSupabase } from '@/lib/supabase/server';
import { ErrorNote, PageHeader } from '@/components/console/ui';
import { AccountRequests, type AccountRequest } from './AccountRequests';
import { decideDelete } from './actions';
import { getT } from '@/lib/consoleLang';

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
export default async function Deletions() {
  const t = await getT();
  const supabase = await serverSupabase();
  const { data, error } = await supabase!.rpc('platform_delete_requests');
  if (error) return <ErrorNote message={error.message} />;
  const accounts = await supabase!.rpc('platform_account_deletions');
  const rows = (data ?? []) as unknown as Req[];
  return (
    <main>
      <PageHeader title={t('Delete requests')} />
      <p className="muted">
        {t('Deleting at once needs two platform admins. Ask from the institution\'s page; someone else approves here. Approving deletes everything at once and can\'t be undone.')}
      </p>
      {rows.length === 0 ? (
        <p>{t('No requests.')}</p>
      ) : (
        <div className="table-wrap"><table>
          <thead>
            <tr><th>{t('Institution')}</th><th>{t('Reason')}</th><th>{t('Asked')}</th><th>{t('State')}</th><th /></tr>
          </thead>
          <tbody>
            {rows.map((r) => (
              <tr key={r.id}>
                <td><a href={`/console/institutions/${r.institution_id}`}>{r.institution ?? r.institution_id}</a></td>
                <td>{r.reason}</td>
                <td>{r.requested_by} · {dhakaTime(r.requested_at)}</td>
                <td>
                  {t(r.state)}
                  {r.state === 'pending' && <div className="muted">{t('until')} {dhakaTime(r.expires_at)}</div>}
                  {r.decided_by && <div className="muted">{r.decided_by} · {dhakaTime(r.decided_at)}{r.decision_note ? ` · ${r.decision_note}` : ''}</div>}
                </td>
                <td>
                  {r.state === 'pending' && (
                    <form action={decideDelete} className="row">
                      <input type="hidden" name="request" value={r.id} />
                      <input name="note" placeholder={t('Note')} maxLength={500} />
                      {!r.mine && <button type="submit" name="decision" value="approve" className="danger">{t('Approve and delete')}</button>}
                      <button type="submit" name="decision" value="reject">{r.mine ? t('Cancel') : t('Reject')}</button>
                    </form>
                  )}
                </td>
              </tr>
            ))}
          </tbody>
        </table></div>
      )}
      <AccountRequests rows={(accounts.data ?? []) as unknown as AccountRequest[]} error={accounts.error?.message} />
    </main>
  );
}
