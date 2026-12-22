import { dhakaTime } from '@/lib/console';
import { serverSupabase } from '@/lib/supabase/server';
import { ErrorNote, PageHeader } from '@/components/console/ui';
import { addFlagPerson, removeFlagPerson, saveFlag, targetFlag } from './actions';
import { getT } from '@/lib/consoleLang';

type Flag = {
  key: string; description: string; state: 'off' | 'some' | 'all'; percent: number; killed: boolean; updated_at: string;
  targets: { institution: string; name: string; enabled: boolean }[];
  people: { id: string; name: string; role: string | null; member: string | null }[];
};
type Inst = { id: string; name: string; slug: string };

// Feature flags (§8.2 item 5). Order of checks: kill switch, then an institution override, then off / some % / all.
// A role or a named member (D302) only adds: it never beats the kill switch or an "off" override.
export default async function Flags() {
  const t = await getT();
  const supabase = await serverSupabase();
  const { data, error } = await supabase!.rpc('platform_flags');
  if (error) return <ErrorNote message={error.message} />;
  const flags = (data ?? []) as unknown as Flag[];
  const { data: insts } = await supabase!.rpc('platform_list_institutions', { p_search: null, p_status: null });
  const institutions = (insts ?? []) as unknown as Inst[];
  return (
    <main>
      <PageHeader title={t('Feature flags')} />
      <div className="table-wrap"><table>
        <thead><tr><th>{t('Flag')}</th><th>{t('State')}</th><th>{t('Overrides')}</th><th>{t('Change')}</th></tr></thead>
        <tbody>
          {flags.map((f) => (
            <tr key={f.key}>
              <td><strong>{f.key}</strong><div className="muted">{f.description}</div><div className="muted">{dhakaTime(f.updated_at)}</div></td>
              <td>{f.killed ? <strong className="error">{t('Killed')}</strong> : f.state === 'some' ? `${f.percent} %` : f.state}</td>
              <td className="muted">
                {f.targets.map((x) => `${x.name}: ${t(x.enabled ? 'on' : 'off')}`).join(', ') || (f.people.length ? '' : '—')}
                {f.people.map((p) => (
                  <form key={p.id} action={removeFlagPerson} className="row">
                    <input type="hidden" name="id" value={p.id} />
                    <span>{p.name}: {p.role ? t('role {0}', p.role) : p.member ?? t('member')} {t('on')}</span>
                    <input name="reason" required minLength={3} placeholder={t('Reason')} aria-label={t('Reason to remove')} />
                    <button type="submit">{t('Remove')}</button>
                  </form>
                ))}
              </td>
              <td>
                <form action={saveFlag} className="row">
                  <input type="hidden" name="key" value={f.key} />
                  <input type="hidden" name="description" value={f.description} />
                  <select name="state" defaultValue={f.state}>
                    <option value="off">{t('off')}</option>
                    <option value="some">{t('some')}</option>
                    <option value="all">{t('all')}</option>
                  </select>
                  <input name="percent" type="number" min={0} max={100} defaultValue={f.percent} aria-label={t('Percent')} />
                  <label className="check"><input type="checkbox" name="killed" defaultChecked={f.killed} /> {t('Kill')}</label>
                  <input name="reason" required minLength={3} placeholder={t('Reason')} />
                  <button type="submit">{t('Save')}</button>
                </form>
                <form action={targetFlag} className="row">
                  <input type="hidden" name="key" value={f.key} />
                  <select name="institution" required defaultValue="">
                    <option value="">{t('Institution…')}</option>
                    {institutions.map((i) => <option key={i.id} value={i.id}>{i.name}</option>)}
                  </select>
                  <select name="enabled" defaultValue="on">
                    <option value="on">{t('Force on')}</option>
                    <option value="off">{t('Force off')}</option>
                    <option value="">{t('Remove override')}</option>
                  </select>
                  <input name="reason" required minLength={3} placeholder={t('Reason')} />
                  <button type="submit">{t('Set')}</button>
                </form>
                <form action={addFlagPerson} className="row">
                  <input type="hidden" name="key" value={f.key} />
                  <select name="institution" required defaultValue="" aria-label={t('Institution for a role or member')}>
                    <option value="">{t('Institution…')}</option>
                    {institutions.map((i) => <option key={i.id} value={i.id}>{i.name}</option>)}
                  </select>
                  <input name="role" placeholder={t('Role key, e.g. counsellor')} />
                  <input name="member" placeholder={t('or member’s email / phone')} />
                  <input name="reason" required minLength={3} placeholder={t('Reason')} />
                  <button type="submit">{t('Turn on for them')}</button>
                </form>
              </td>
            </tr>
          ))}
          {flags.length === 0 && <tr><td colSpan={4}>{t('No flags yet')}</td></tr>}
        </tbody>
      </table></div>
      <h2>{t('New flag')}</h2>
      <form action={saveFlag} className="stack">
        <label>{t('Key')}<input name="key" required pattern="[a-z][a-z0-9_]{1,40}" /></label>
        <label>{t('What it turns on')}<input name="description" required /></label>
        <select name="state" defaultValue="off">
          <option value="off">{t('off')}</option>
          <option value="some">{t('some')}</option>
          <option value="all">{t('all')}</option>
        </select>
        <label>{t('Percent (for some)')}<input name="percent" type="number" min={0} max={100} defaultValue={0} /></label>
        <label>{t('Reason')}<input name="reason" required minLength={3} /></label>
        <button type="submit">{t('Create flag')}</button>
      </form>
    </main>
  );
}
