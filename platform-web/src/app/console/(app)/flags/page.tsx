import { dhakaTime } from '@/lib/console';
import { serverSupabase } from '@/lib/supabase/server';
import { ErrorNote, PageHeader } from '@/components/console/ui';
import { addFlagPerson, removeFlagPerson, saveFlag, targetFlag } from './actions';

type Flag = {
  key: string; description: string; state: 'off' | 'some' | 'all'; percent: number; killed: boolean; updated_at: string;
  targets: { institution: string; name: string; enabled: boolean }[];
  people: { id: string; name: string; role: string | null; member: string | null }[];
};
type Inst = { id: string; name: string; slug: string };

// Feature flags (§8.2 item 5). Order of checks: kill switch, then an institution override, then off / some % / all.
// A role or a named member (D302) only adds: it never beats the kill switch or an "off" override.
export default async function Flags() {
  const supabase = await serverSupabase();
  const { data, error } = await supabase!.rpc('platform_flags');
  if (error) return <ErrorNote message={error.message} />;
  const flags = (data ?? []) as unknown as Flag[];
  const { data: insts } = await supabase!.rpc('platform_list_institutions', { p_search: null, p_status: null });
  const institutions = (insts ?? []) as unknown as Inst[];
  return (
    <main>
      <PageHeader title="Feature flags" />
      <div className="table-wrap"><table>
        <thead><tr><th>Flag</th><th>State</th><th>Overrides</th><th>Change</th></tr></thead>
        <tbody>
          {flags.map((f) => (
            <tr key={f.key}>
              <td><strong>{f.key}</strong><div className="muted">{f.description}</div><div className="muted">{dhakaTime(f.updated_at)}</div></td>
              <td>{f.killed ? <strong className="error">Killed</strong> : f.state === 'some' ? `${f.percent} %` : f.state}</td>
              <td className="muted">
                {f.targets.map((t) => `${t.name}: ${t.enabled ? 'on' : 'off'}`).join(', ') || (f.people.length ? '' : '—')}
                {f.people.map((p) => (
                  <form key={p.id} action={removeFlagPerson} className="row">
                    <input type="hidden" name="id" value={p.id} />
                    <span>{p.name}: {p.role ? `role ${p.role}` : p.member ?? 'member'} on</span>
                    <input name="reason" required minLength={3} placeholder="Reason" aria-label="Reason to remove" />
                    <button type="submit">Remove</button>
                  </form>
                ))}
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
                  <label className="check"><input type="checkbox" name="killed" defaultChecked={f.killed} /> Kill</label>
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
                <form action={addFlagPerson} className="row">
                  <input type="hidden" name="key" value={f.key} />
                  <select name="institution" required defaultValue="" aria-label="Institution for a role or member">
                    <option value="">Institution…</option>
                    {institutions.map((i) => <option key={i.id} value={i.id}>{i.name}</option>)}
                  </select>
                  <input name="role" placeholder="Role key, e.g. counsellor" />
                  <input name="member" placeholder="or member’s email / phone" />
                  <input name="reason" required minLength={3} placeholder="Reason" />
                  <button type="submit">Turn on for them</button>
                </form>
              </td>
            </tr>
          ))}
          {flags.length === 0 && <tr><td colSpan={4}>No flags yet</td></tr>}
        </tbody>
      </table></div>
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
