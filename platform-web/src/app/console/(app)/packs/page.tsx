import { dhakaTime } from '@/lib/console';
import { serverSupabase } from '@/lib/supabase/server';
import { ErrorNote, PageHeader } from '@/components/console/ui';
import { applyPack, deletePack } from './actions';
import { getT } from '@/lib/consoleLang';

type Pack = { id: string; name: string; version: number; note: string | null; source: string | null; by: string | null; created_at: string; rows: Record<string, number> | null };
type Diff = Record<string, { added: string[]; changed: { key: string; fields: string[] }[]; same: number }>;
type Inst = { id: string; name: string; slug: string };

// Packs (§8.2 item 1): saved setups, a preview against an institution (added / changed / same), and apply.
export default async function Packs({ searchParams }: { searchParams: Promise<{ pack?: string; inst?: string }> }) {
  const t = await getT();
  const { pack, inst } = await searchParams;
  const supabase = await serverSupabase();
  const { data, error } = await supabase!.rpc('platform_packs_list');
  if (error) return <ErrorNote message={error.message} />;
  const packs = ((data as { packs: Pack[] }).packs ?? []) as Pack[];
  const { data: insts } = await supabase!.rpc('platform_list_institutions', { p_search: null, p_status: null });
  const institutions = ((insts ?? []) as unknown as Inst[]);
  let diff: Diff | null = null;
  let diffError: string | null = null;
  if (pack && inst) {
    const r = await supabase!.rpc('platform_pack_preview', { p_pack: pack, p_institution: inst });
    if (r.error) diffError = t(r.error.message);
    else diff = r.data as unknown as Diff;
  }
  return (
    <main>
      <PageHeader title={t('Configuration packs')} />
      <p className="muted">{t('Save a pack from an institution\'s page. A pack holds settings, modules, terms, roles, fields, courses, stages, sources, Not Now reasons, tags, shared templates, concessions, number patterns, documents and approval flows — never leads or people.')}</p>
      <div className="table-wrap"><table>
        <thead><tr><th>{t('Pack')}</th><th>{t('From')}</th><th>{t('Rows')}</th><th>{t('Saved')}</th><th></th></tr></thead>
        <tbody>
          {packs.map((p) => (
            <tr key={p.id}>
              <td><strong>{p.name}</strong> v{p.version}{p.note ? <div className="muted">{p.note}</div> : null}</td>
              <td>{p.source ?? '—'}</td>
              <td className="muted">{Object.entries(p.rows ?? {}).filter(([, n]) => n > 0).map(([k, n]) => `${k} ${n}`).join(', ')}</td>
              <td className="muted">{dhakaTime(p.created_at)} · {p.by ?? ''}</td>
              <td>
                <form action={deletePack}><input type="hidden" name="pack" value={p.id} /><button type="submit" className="danger-outline small">{t('Delete')}</button></form>
              </td>
            </tr>
          ))}
          {packs.length === 0 && <tr><td colSpan={5}>{t('No packs saved yet')}</td></tr>}
        </tbody>
      </table></div>
      <h2>{t('Preview and apply')}</h2>
      <form className="row">
        <select name="pack" defaultValue={pack ?? ''} required>
          <option value="">{t('Pack…')}</option>
          {packs.map((p) => <option key={p.id} value={p.id}>{p.name} v{p.version}</option>)}
        </select>
        <select name="inst" defaultValue={inst ?? ''} required>
          <option value="">{t('Institution…')}</option>
          {institutions.map((i) => <option key={i.id} value={i.id}>{i.name} ({i.slug})</option>)}
        </select>
        <button type="submit">{t('Preview')}</button>
      </form>
      {diffError && <p role="alert" className="error">{diffError}</p>}
      {diff && (
        <>
          <div className="table-wrap"><table>
            <thead><tr><th>{t('Part')}</th><th>{t('New')}</th><th>{t('Different')}</th><th>{t('Same')}</th></tr></thead>
            <tbody>
              {Object.entries(diff).map(([part, d]) => (
                <tr key={part}>
                  <td>{part}</td>
                  <td>{d.added.length > 0 ? d.added.slice(0, 12).join(', ') : '—'}</td>
                  <td>{d.changed.length > 0 ? d.changed.slice(0, 12).map((c) => `${c.key} (${c.fields.join(', ')})`).join('; ') : '—'}</td>
                  <td>{d.same}</td>
                </tr>
              ))}
            </tbody>
          </table></div>
          <form action={applyPack} className="stack">
            <input type="hidden" name="pack" value={pack} />
            <input type="hidden" name="institution" value={inst} />
            <label className="check"><input type="checkbox" name="overwrite" /> {t('Also change the rows that are different (otherwise only new rows are added)')}</label>
            <label>{t('Reason')}<input name="reason" required minLength={3} maxLength={300} /></label>
            <button type="submit">{t('Apply pack')}</button>
          </form>
        </>
      )}
    </main>
  );
}
