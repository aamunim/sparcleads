import { dhakaTime } from '@/lib/console';
import { serverSupabase } from '@/lib/supabase/server';
import { saveFlag, targetFlag } from './actions';

type Flag = {
  key: string; description: string; state: 'off' | 'some' | 'all'; percent: number; killed: boolean; updated_at: string;
  targets: { institution: string; name: string; enabled: boolean }[];
};
type Inst = { id: string; name: string; slug: string };

// Feature flags (§8.2 item 5). Order of checks: kill switch, then an institution override, then off / some % / all.
export default async function Flags({ searchParams }: { searchParams: Promise<{ msg?: string }> }) {
  const { msg } = await searchParams;
  const supabase = await serverSupabase();
  const { data, error } = await supabase!.rpc('platform_flags');
  if (error) return <main><p role="alert" className="error">{error.message}</p></main>;
  const flags = (data ?? []) as unknown as Flag[];
  const { data: insts } = await supabase!.rpc('platform_list_institutions', { p_search: null, p_status: null });
  const institutions = (insts ?? []) as unknown as Inst[];
  return (
    <main className="wide">
      <h1>Feature flags</h1>
      {msg && <p role="status">{msg}</p>}
      <table>
        <thead><tr><th>Flag</th><th>State</th><th>Overrides</th><th>Change</th></tr></thead>
        <tbody>
          {flags.map((f) => (
            <tr key={f.key}>
              <td><strong>{f.key}</strong><div className="muted">{f.description}</div><div className="muted">{dhakaTime(f.updated_at)}</div></td>
              <td>{f.killed ? <strong className="error">Killed</strong> : f.state === 'some' ? `${f.percent} %` : f.state}</td>
              <td className="muted">
                {f.targets.map((t) => `${t.name}: ${t.enabled ? 'on' : 'off'}`).join(', ') || '—'}
              </td>
              <td>
                <form action={saveFlag} className="row">
                  <input type="hidden" name="key" value={f.key} />
                  <input type="hidden" name="description" value={f.description} />
                  <select name="state" defaultValue={f.state}>
                    <option value="off">off</option>
                    <option value="some">some</option>
                    <option value="all">all</option>
                  </select>
                  <input name="percent" type="number" min={0} max={100} defaultValue={f.percent} aria-label="Percent" />
                  <label><input type="checkbox" name="killed" defaultChecked={f.killed} /> Kill</label>
                  <input name="reason" required minLength={3} placeholder="Reason" />
                  <button type="submit">Save</button>
                </form>
                <form action={targetFlag} className="row">
                  <input type="hidden" name="key" value={f.key} />
                  <select name="institution" required defaultValue="">
                    <option value="">Institution…</option>
                    {institutions.map((i) => <option key={i.id} value={i.id}>{i.name}</option>)}
                  </select>
                  <select name="enabled" defaultValue="on">
                    <option value="on">Force on</option>
                    <option value="off">Force off</option>
                    <option value="">Remove override</option>
                  </select>
                  <input name="reason" required minLength={3} placeholder="Reason" />
                  <button type="submit">Set</button>
                </form>
              </td>
            </tr>
          ))}
          {flags.length === 0 && <tr><td colSpan={4}>No flags yet</td></tr>}
        </tbody>
      </table>
      <h2>New flag</h2>
      <form action={saveFlag} className="stack">
        <label>Key<input name="key" required pattern="[a-z][a-z0-9_]{1,40}" /></label>
        <label>What it turns on<input name="description" required /></label>
        <select name="state" defaultValue="off">
          <option value="off">off</option>
          <option value="some">some</option>
          <option value="all">all</option>
        </select>
        <label>Percent (for some)<input name="percent" type="number" min={0} max={100} defaultValue={0} /></label>
        <label>Reason<input name="reason" required minLength={3} /></label>
        <button type="submit">Create flag</button>
      </form>
    </main>
  );
}
