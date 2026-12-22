import { serverSupabase } from './supabase/server';
import { rulesFrom, type FieldDef, type Rules } from './webForm';

const layout = (x: { data: unknown } | null) => (x?.data as { layout?: { layout?: unknown } | null } | null)?.layout?.layout ?? null;

/** The institution's own lead fields, its layout and its branches. Edit falls back to the Add layout, as in the app. */
export async function leadForm(edit: boolean): Promise<{ rules: Rules; defs: FieldDef[]; branches: { id: string; name: string }[]; error: string | null }> {
  const supabase = (await serverSupabase())!;
  const form = (key: string) => supabase.rpc('get_form', { p_form_key: key });
  const [own, add, fields, branches] = await Promise.all([
    edit ? form('edit_lead') : null, form('add_lead'), supabase.rpc('fields_list', { p_entity: 'lead' }),
    supabase.from('branches').select('id, name').eq('is_active', true).order('name'),
  ]);
  return {
    rules: rulesFrom(layout(own) ?? layout(add)), defs: (fields.data ?? []) as unknown as FieldDef[], branches: branches.data ?? [],
    error: (own?.error ?? add.error ?? fields.error ?? branches.error)?.message ?? null,
  };
}

/** The layout and own fields of another form, such as payments (D258). */
export async function recordForm(key: string, entity: string): Promise<{ rules: Rules; defs: FieldDef[]; error: string | null }> {
  const supabase = (await serverSupabase())!;
  const [form, fields] = await Promise.all([supabase.rpc('get_form', { p_form_key: key }), supabase.rpc('fields_list', { p_entity: entity })]);
  return { rules: rulesFrom(layout(form)), defs: (fields.data ?? []) as unknown as FieldDef[], error: (form.error ?? fields.error)?.message ?? null };
}
