import { cache } from 'react';
import { serverSupabase } from './supabase/server';
import type { Lang } from './consoleText';
import { filterSettings } from './webLeadFilters';
import type { FieldDef } from './webForm';
import type { View } from './webLeads';

// The names behind the ids of a lead (D339), read once per request.

type Item = { id: string; name: string; name_bn?: string | null; is_active: boolean };
export type Person = { user_id: string; name: string; is_me: boolean };
type Stage = Item & { kind: string; note_required: boolean; ask_date: boolean; date_label: string | null; course_ids: string[] | null };
export type LostReason = Item & { parent_id: string | null; asks_competitor: boolean; note_required: boolean; course_ids: string[] | null };
export type Lookups = { stages: Stage[]; reasons: LostReason[]; sources: Item[]; courses: (Item & { branch_id: string | null })[]; tags: Item[]; people: Person[]; timeZone: string };

export const itemName = (x: Item | undefined, lang: Lang) => (x ? (lang === 'bn' && x.name_bn?.trim()) || x.name : '');

export const timeZone = cache(async (institution: string): Promise<string> => {
  const supabase = await serverSupabase();
  const { data } = await supabase!.from('institutions').select('time_zone').eq('id', institution).maybeSingle();
  return data?.time_zone || 'Asia/Dhaka';
});

/** The branches the signed-in member works in; null when there is no limit (D389). */
export const myBranches = cache(async (): Promise<string[] | null> => {
  const { data } = await (await serverSupabase())!.rpc('my_branches');
  return (data as string[] | null) ?? null;
});
/** Whether something of this branch is offered; what has no branch is for everybody. */
export const worksIn = (mine: string[] | null, branch: string | null | undefined): boolean => !mine || !branch || mine.includes(branch);

export const lookups = cache(async (institution: string): Promise<Lookups> => {
  const supabase = (await serverSupabase())!;
  const [stages, reasons, sources, courses, tags, people, tz] = await Promise.all([
    supabase.from('pipeline_stages').select('id, name, name_bn, is_active, kind, note_required, ask_date, date_label, course_ids').order('sort_order'),
    supabase.from('lost_reasons').select('id, name, name_bn, is_active, parent_id, asks_competitor, note_required, course_ids').order('sort_order'),
    supabase.from('lead_sources').select('id, name, name_bn, is_active').order('sort_order'),
    supabase.from('courses').select('id, name, name_bn, is_active, branch_id').order('sort_order'),
    supabase.from('tags').select('id, name, is_active').order('sort_order'),
    supabase.rpc('handover_people'),
    timeZone(institution),
  ]);
  return {
    stages: stages.data ?? [], reasons: reasons.data ?? [], sources: sources.data ?? [], courses: courses.data ?? [], tags: tags.data ?? [],
    people: (people.data ?? []) as unknown as Person[], timeZone: tz,
  };
});

/** The lists only the leads table needs: for its other filters and columns, with what an admin switched off (D379). */
export async function tableLists() {
  const supabase = (await serverSupabase())!;
  const [campaigns, types, branches, departments, batches, settings, fields, ai, mine] = await Promise.all([
    supabase.from('campaigns').select('id, name, is_active').order('sort_order'),
    supabase.from('lead_types').select('id, name, is_active').order('sort_order'),
    supabase.from('branches').select('id, name, is_active').order('name'),
    supabase.from('departments').select('id, name, is_active, branch_id').order('sort_order'),
    supabase.from('batches').select('id, name, is_active').order('sort_order'),
    supabase.rpc('lead_filter_settings'),
    supabase.rpc('fields_list', { p_entity: 'lead' }),
    supabase.rpc('ai_chance_can_view'),
    myBranches(),
  ]);
  return {
    campaigns: (campaigns.data ?? []) as Item[], types: (types.data ?? []) as Item[], branches: (branches.data ?? []).map((x) => ({ ...x, is_active: x.is_active && worksIn(mine, x.id) })) as Item[], // still named, not offered
    departments: (departments.data ?? []).map((x) => ({ ...x, is_active: x.is_active && worksIn(mine, x.branch_id) })) as Item[], batches: (batches.data ?? []) as Item[],
    settings: filterSettings((settings.data as unknown as { value?: unknown } | null)?.value),
    fields: ((fields.data ?? []) as unknown as FieldDef[]).filter((f) => !f.archived), ai: ai.data === true,
  };
}

export async function leadViews(): Promise<View[]> {
  const supabase = (await serverSupabase())!;
  const { data } = await supabase.rpc('list_views');
  return (data as unknown as { views: View[] } | null)?.views ?? [];
}

/** Open stages and reasons that fit a lead's courses (none set: all), named for the forms. */
export function choicesFor(look: Lookups, courses: string[] | null, lang: Lang) {
  const fits = (x: { is_active: boolean; course_ids: string[] | null }) => x.is_active && (!courses || !x.course_ids?.length || x.course_ids.some((c) => courses.includes(c)));
  return {
    stages: look.stages.filter((s) => s.kind === 'open' && fits(s))
      .map((s) => ({ id: s.id, name: itemName(s, lang), noteRequired: s.note_required, askDate: s.ask_date, dateLabel: s.date_label })),
    reasons: look.reasons.filter(fits)
      .map((r) => ({ id: r.id, name: itemName(r, lang), parent: r.parent_id, asksWhere: r.asks_competitor, noteRequired: r.note_required })),
    people: look.people.map((x) => ({ id: x.user_id, name: x.name })),
    tags: look.tags.filter((x) => x.is_active).map((x) => ({ id: x.id, name: x.name })),
  };
}
