import Link from 'next/link';
import { LIST_SORTS, dhakaTime, institutionListArgs, meterText, statusLabel, type InstitutionRow } from '@/lib/console';
import { serverSupabase } from '@/lib/supabase/server';
import { bulkExtendTrial } from './institutions/actions';

type Q = Record<string, string | undefined>;
type Props = { searchParams: Promise<Q> };

const STATUSES = ['trial', 'active', 'past_due', 'grace', 'read_only', 'suspended', 'pending_deletion', 'closing'];
const TYPES = ['kg', 'primary', 'high_school', 'college', 'polytechnic', 'university', 'coaching'];

// Institutions list (§8.4.3): columns, filters, sorting, 50 a page, bulk extend trial and CSV export.
export default async function InstitutionsPage({ searchParams }: Props) {
  const q = await searchParams;
  const supabase = await serverSupabase();
  const args = institutionListArgs(q);
  const [{ data, error }, { data: pl }] = await Promise.all([
    supabase!.rpc('platform_institutions_list', { p: args as never }),
    supabase!.rpc('platform_plans'),
  ]);
  const res = (data ?? { rows: [], total: 0, page: 1, size: 50 }) as { rows: InstitutionRow[]; total: number; page: number; size: number };
  const plans = (pl ?? []) as unknown as { key: string; name_en: string }[];
  const keep = Object.fromEntries(Object.entries(q).filter(([k, v]) => v && k !== 'page' && k !== 'msg')) as Record<string, string>;
  const href = (extra: Record<string, string>) => `/console?${new URLSearchParams({ ...keep, ...extra }).toString()}`;
  const pages = Math.max(1, Math.ceil(res.total / res.size));
  return (
    <main className="wide">
      <h1>Institutions</h1>
      {q.msg && <p role="status">{q.msg}</p>}
      <form className="row">
        <input name="q" defaultValue={q.q} placeholder="Name, short id, owner email or phone" aria-label="Search" />
        <select name="status" defaultValue={q.status ?? ''} aria-label="Status">
          <option value="">Any status</option>
          {STATUSES.map((s) => <option key={s} value={s}>{statusLabel(s)}</option>)}
        </select>
        <select name="plan" defaultValue={q.plan ?? ''} aria-label="Plan">
          <option value="">Any plan</option>
          {plans.map((p) => <option key={p.key} value={p.key}>{p.name_en}</option>)}
        </select>
        <select name="type" defaultValue={q.type ?? ''} aria-label="Type">
          <option value="">Any type</option>
          {TYPES.map((t) => <option key={t} value={t}>{t}</option>)}
        </select>
        <label>From<input type="date" name="from" defaultValue={q.from} /></label>
        <label>To<input type="date" name="to" defaultValue={q.to} /></label>
        <label><input type="checkbox" name="trial" value="1" defaultChecked={q.trial === '1'} /> Trial ending in 7 days</label>
        <label><input type="checkbox" name="web" value="1" defaultChecked={q.web === '1'} /> Web add-on</label>
        <label>Health below<input type="number" name="health" min={1} max={100} defaultValue={q.health} style={{ width: 70 }} /></label>
        <select name="sort" defaultValue={q.sort ?? 'created'} aria-label="Sort">
          {LIST_SORTS.map((s) => <option key={s} value={s}>Sort: {s.replace('_', ' ')}</option>)}
        </select>
        <button type="submit">Show</button>
        <a href={`/console/institutions/csv?${new URLSearchParams(keep).toString()}`}>Export CSV</a>
      </form>
      {error && <p role="alert" className="error">{error.message} <a href={href({})}>Retry</a></p>}
      {!error && res.rows.length === 0 && <p>Nothing here yet.</p>}
      {res.rows.length > 0 && (
        <form action={bulkExtendTrial}>
          <p className="muted">{res.total} institution(s)</p>
          <table>
            <thead>
              <tr>
                <th></th><th>Name</th><th>Type</th><th>Plan</th><th>Status</th><th>Owner</th><th>Members</th><th>Open leads</th>
                <th>SMS (month)</th><th>AI (month)</th><th>Last activity</th><th>Created</th><th>Health</th>
              </tr>
            </thead>
            <tbody>
              {res.rows.map((r) => (
                <tr key={r.id}>
                  <td><input type="checkbox" name="id" value={r.id} aria-label={`Select ${r.name}`} /></td>
                  <td><Link href={`/console/institutions/${r.id}`}>{r.name}</Link><div className="muted">{r.short_id}</div></td>
                  <td className="muted">{r.types.join(', ') || '—'}</td>
                  <td>{r.plan?.name ?? '—'}</td>
                  <td>{statusLabel(r.status)}</td>
                  <td className="muted">{r.owner ?? '—'}</td>
                  <td>{meterText(r.members)}</td>
                  <td>{meterText(r.open_leads)}</td>
                  <td>{r.sms_month}</td>
                  <td>{r.ai_month}</td>
                  <td className="muted">{dhakaTime(r.last_activity) || 'never'}</td>
                  <td className="muted">{new Date(r.created_at).toLocaleDateString('en-GB', { timeZone: 'Asia/Dhaka' })}</td>
                  <td className={r.health < 60 ? 'error' : undefined}>{r.health}</td>
                </tr>
              ))}
            </tbody>
          </table>
          <p>
            {res.page > 1 && <a href={href({ page: String(res.page - 1) })}>← Previous</a>} Page {res.page} of {pages}{' '}
            {res.page < pages && <a href={href({ page: String(res.page + 1) })}>Next →</a>}
          </p>
          <fieldset className="row">
            <legend>Selected: extend trial</legend>
            <label>Days<input type="number" name="days" min={1} max={90} defaultValue={7} required /></label>
            <input name="reason" required minLength={3} placeholder="Reason" />
            <button type="submit">Extend trial</button>
          </fieldset>
        </form>
      )}
    </main>
  );
}
