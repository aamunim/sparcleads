import { serverSupabase } from './supabase/server';
import { rulesFrom, type FieldDef, type Rules } from './webForm';

/** The institution's own lead fields, its layout and its branches. Edit falls back to the Add layout, as in the app. */
export async function leadForm(edit: boolean): Promise<{ rules: Rules; defs: FieldDef[]; branches: { id: string; name: string }[]; error: string | null }> {
  const supabase = (await serverSupabase())!;
  const form = (key: string) => supabase.rpc('get_form', { p_form_key: key });
  const [own, add, fields, branches] = await Promise.all([
    edit ? form('edit_lead') : null, form('add_lead'), supabase.rpc('fields_list', { p_entity: 'lead' }),
    supabase.from('branches').select('id, name').eq('is_active', true).order('name'),
  ]);
  const layout = (x: { data: unknown } | null) => (x?.data as { layout?: { layout?: unknown } | null } | null)?.layout?.layout ?? null;
  return {
    rules: rulesFrom(layout(own) ?? layout(add)), defs: (fields.data ?? []) as unknown as FieldDef[], branches: branches.data ?? [],
    error: (own?.error ?? add.error ?? fields.error ?? branches.error)?.message ?? null,
  };
}
