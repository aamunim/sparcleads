import { auditArgs, dhakaTime } from '@/lib/console';
import { serverSupabase } from '@/lib/supabase/server';
import { ErrorNote, PageHeader } from '@/components/console/ui';

type Row = { id: number; at: string; action: string; actor: string | null; institution_id: string | null; institution: string | null; reason: string | null; before: unknown; after: unknown };
type Q = { action?: string; inst?: string; from?: string; to?: string; before?: string };

// Platform audit log (§8.4.9): append-only; filter by action prefix, institution and Dhaka dates; 50 a page; CSV export.
export default async function Audit({ searchParams }: { searchParams: Promise<Q> }) {
  const q = await searchParams;
  const supabase = await serverSupabase();
  const { data, error } = await supabase!.rpc('platform_audit_list', auditArgs(q));
  if (error) return <ErrorNote message={error.message} />;
  const rows = (data ?? []) as unknown as Row[];
  const qs = new URLSearchParams(Object.entries({ ...q, before: undefined }).filter(([, v]) => v) as [string, string][]);
  return (
    <main>
      <PageHeader title="Audit log" />
      <form className="row">
        <input name="action" placeholder="Action (e.g. plan. or support.)" defaultValue={q.action} />
        <input name="inst" placeholder="Institution id" defaultValue={q.inst} />
        <label>From<input type="date" name="from" defaultValue={q.from} /></label>
        <label>To<input type="date" name="to" defaultValue={q.to} /></label>
        <button type="submit">Filter</button>
        <a href={`/console/audit/csv?${qs.toString()}`}>Export CSV</a>
      </form>
      <div className="table-wrap"><table>
        <thead><tr><th>When</th><th>Admin</th><th>Action</th><th>Institution</th><th>Reason</th><th>Details</th></tr></thead>
        <tbody>
          {rows.map((r) => (
            <tr key={r.id}>
              <td>{dhakaTime(r.at)}</td>
              <td>{r.actor ?? '—'}</td>
              <td>{r.action}</td>
              <td>{r.institution_id ? <a href={`/console/institutions/${r.institution_id}`}>{r.institution ?? r.institution_id}</a> : '—'}</td>
              <td>{r.reason ?? ''}</td>
              <td><details><summary>JSON</summary><pre>{JSON.stringify({ before: r.before, after: r.after }, null, 2)}</pre></details></td>
            </tr>
          ))}
          {rows.length === 0 && <tr><td colSpan={6}>Nothing here yet</td></tr>}
        </tbody>
      </table></div>
      {rows.length === 50 && <p><a href={`/console/audit?${qs.toString()}&before=${rows[rows.length - 1].id}`}>Older</a></p>}
    </main>
  );
}
