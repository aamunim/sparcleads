import { auditArgs, dhakaTime } from '@/lib/console';
import { serverSupabase } from '@/lib/supabase/server';
import { ErrorNote, PageHeader } from '@/components/console/ui';
import { getT } from '@/lib/consoleLang';

type Row = { id: number; at: string; action: string; actor: string | null; institution_id: string | null; institution: string | null; reason: string | null; before: unknown; after: unknown };
type Q = { action?: string; inst?: string; from?: string; to?: string; before?: string };

// Platform audit log (§8.4.9): append-only; filter by action prefix, institution and Dhaka dates; 50 a page; CSV export.
export default async function Audit({ searchParams }: { searchParams: Promise<Q> }) {
  const t = await getT();
  const q = await searchParams;
  const supabase = await serverSupabase();
  const { data, error } = await supabase!.rpc('platform_audit_list', auditArgs(q));
  if (error) return <ErrorNote message={error.message} />;
  const rows = (data ?? []) as unknown as Row[];
  const qs = new URLSearchParams(Object.entries({ ...q, before: undefined }).filter(([, v]) => v) as [string, string][]);
  return (
    <main>
      <PageHeader title={t('Audit log')} />
      <form className="row">
        <input name="action" placeholder={t('Action (e.g. plan. or support.)')} defaultValue={q.action} />
        <input name="inst" placeholder={t('Institution id')} defaultValue={q.inst} />
        <label>{t('From')}<input type="date" name="from" defaultValue={q.from} /></label>
        <label>{t('To')}<input type="date" name="to" defaultValue={q.to} /></label>
        <button type="submit">{t('Filter')}</button>
        <a href={`/console/audit/csv?${qs.toString()}`}>{t('Export CSV')}</a>
      </form>
      <div className="table-wrap"><table>
        <thead><tr><th>{t('When')}</th><th>{t('Admin')}</th><th>{t('Action')}</th><th>{t('Institution')}</th><th>{t('Reason')}</th><th>{t('Details')}</th></tr></thead>
        <tbody>
          {rows.map((r) => (
            <tr key={r.id}>
              <td>{dhakaTime(r.at)}</td>
              <td>{r.actor ?? '—'}</td>
              <td>{r.action}</td>
              <td>{r.institution_id ? <a href={`/console/institutions/${r.institution_id}`}>{r.institution ?? r.institution_id}</a> : '—'}</td>
              <td>{r.reason ?? ''}</td>
              <td><details><summary>{t('JSON')}</summary><pre>{JSON.stringify({ before: r.before, after: r.after }, null, 2)}</pre></details></td>
            </tr>
          ))}
          {rows.length === 0 && <tr><td colSpan={6}>{t('Nothing here yet')}</td></tr>}
        </tbody>
      </table></div>
      {rows.length === 50 && <p><a href={`/console/audit?${qs.toString()}&before=${rows[rows.length - 1].id}`}>{t('Older')}</a></p>}
    </main>
  );
}
