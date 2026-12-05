import { GRANT_STATE, dhakaTime } from '@/lib/console';
import { serverSupabase } from '@/lib/supabase/server';
import { supportFix } from './actions';

type Grant = { id: string; purpose: string; access: string; act_as_role: string; state: string; ends_at: string | null; institution: string };
type Meter = { meter: string; used: number; max: number | null; level: string };
type Support = { grant: Grant; config: { parts: Record<string, unknown[]> }; meters: Meter[] };

// Support view (§8.4.6): only with an active grant the Super Admin allowed. Opening this page is written to both audit logs.
export default async function SupportView({ params, searchParams }: {
  params: Promise<{ id: string }>; searchParams: Promise<{ msg?: string }>;
}) {
  const { id } = await params;
  const { msg } = await searchParams;
  const supabase = await serverSupabase();
  const { data, error } = await supabase!.rpc('platform_support_config', { p_institution: id });
  if (error) {
    return (
      <main>
        <p role="alert" className="error">{error.message}</p>
        <p><a href={`/console/institutions/${id}`}>Back to the institution</a></p>
      </main>
    );
  }
  const s = data as unknown as Support;
  const parts = Object.entries(s.config.parts ?? {});
  return (
    <main className="wide">
      <h1>Support access · {s.grant.institution}</h1>
      <p className="banner">
        {GRANT_STATE[s.grant.state] ?? s.grant.state} · {s.grant.access === 'fix' ? 'See and fix' : 'See only'} as {s.grant.act_as_role} · until {dhakaTime(s.grant.ends_at)}
        <br />{s.grant.purpose}
      </p>
      {msg && <p role="status">{msg}</p>}
      <h2>Usage</h2>
      <p className="muted">{s.meters.map((m) => `${m.meter} ${m.used}${m.max != null ? `/${m.max}` : ''}`).join(' · ')}</p>
      <h2>Setup</h2>
      {parts.map(([part, rows]) => (
        <details key={part}>
          <summary>{part} ({rows.length})</summary>
          <pre>{JSON.stringify(rows, null, 2)}</pre>
        </details>
      ))}
      {s.grant.access === 'fix' && (
        <>
          <h2>Fix</h2>
          <p className="muted">Paste the rows to add or change for one part, in the same shape as above (rows are matched by their key). Every fix is a new setup version the Super Admin can roll back.</p>
          <form action={supportFix} className="stack">
            <input type="hidden" name="institution" value={id} />
            <select name="part" required defaultValue="">
              <option value="">Part…</option>
              {parts.map(([part]) => <option key={part} value={part}>{part}</option>)}
            </select>
            <label>Rows (JSON list)<textarea name="rows" required rows={8} placeholder='[{"key": "contacted", "name": "Talked once"}]' /></label>
            <label>Reason<input name="reason" required minLength={3} maxLength={300} /></label>
            <button type="submit">Apply fix</button>
          </form>
        </>
      )}
    </main>
  );
}
