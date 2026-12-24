import { serverSupabase } from './supabase/server';
import { myBranches, worksIn } from './webLookups';
import { rulesFrom, type FieldDef, type Rules } from './webForm';

const layout = (x: { data: unknown } | null) => (x?.data as { layout?: { layout?: unknown } | null } | null)?.layout?.layout ?? null;

/**
 * The institution's own lead fields, its layout and the branches to pick from. Edit falls back to the Add layout, as in the app.
 * A member of some branches picks from those only (D389); `asksBranch` still says whether the institution has two or more.
 */
export async function leadForm(edit: boolean): Promise<{ rules: Rules; defs: FieldDef[]; branches: { id: string; name: string }[]; asksBranch: boolean; mine: string[] | null; error: string | null }> {
  const supabase = (await serverSupabase())!;
  const form = (key: string) => supabase.rpc('get_form', { p_form_key: key });
  const [own, add, fields, branches, mine] = await Promise.all([
    edit ? form('edit_lead') : null, form('add_lead'), supabase.rpc('fields_list', { p_entity: 'lead' }),
    supabase.from('branches').select('id, name').eq('is_active', true).order('name'), myBranches(),
  ]);
  return {
    rules: rulesFrom(layout(own) ?? layout(add)), defs: (fields.data ?? []) as unknown as FieldDef[], branches: (branches.data ?? []).filter((b) => worksIn(mine, b.id)),
    asksBranch: (branches.data ?? []).length > 1, mine,
    error: (own?.error ?? add.error ?? fields.error ?? branches.error)?.message ?? null,
  };
}

/** The layout and own fields of another form, such as payments (D258). */
export async function recordForm(key: string, entity: string): Promise<{ rules: Rules; defs: FieldDef[]; error: string | null }> {
  const supabase = (await serverSupabase())!;
  const [form, fields] = await Promise.all([supabase.rpc('get_form', { p_form_key: key }), supabase.rpc('fields_list', { p_entity: entity })]);
  return { rules: rulesFrom(layout(form)), defs: (fields.data ?? []) as unknown as FieldDef[], error: (form.error ?? fields.error)?.message ?? null };
}
