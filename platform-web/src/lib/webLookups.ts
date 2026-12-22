import { cache } from 'react';
import { serverSupabase } from './supabase/server';
import type { Lang } from './consoleText';
import type { View } from './webLeads';

// The names behind the ids of a lead (D339), read once per request.

type Item = { id: string; name: string; name_bn?: string | null; is_active: boolean };
export type Person = { user_id: string; name: string; is_me: boolean };
export type Lookups = { stages: (Item & { kind: string })[]; sources: Item[]; courses: Item[]; tags: Item[]; people: Person[]; timeZone: string };

export const itemName = (x: Item | undefined, lang: Lang) => (x ? (lang === 'bn' && x.name_bn?.trim()) || x.name : '');

export const timeZone = cache(async (institution: string): Promise<string> => {
  const supabase = await serverSupabase();
  const { data } = await supabase!.from('institutions').select('time_zone').eq('id', institution).maybeSingle();
  return data?.time_zone || 'Asia/Dhaka';
});

export const lookups = cache(async (institution: string): Promise<Lookups> => {
  const supabase = (await serverSupabase())!;
  const [stages, sources, courses, tags, people, tz] = await Promise.all([
    supabase.from('pipeline_stages').select('id, name, name_bn, is_active, kind').order('sort_order'),
    supabase.from('lead_sources').select('id, name, name_bn, is_active').order('sort_order'),
    supabase.from('courses').select('id, name, name_bn, is_active').order('sort_order'),
    supabase.from('tags').select('id, name, is_active').order('sort_order'),
    supabase.rpc('handover_people'),
    timeZone(institution),
  ]);
  return {
    stages: stages.data ?? [], sources: sources.data ?? [], courses: courses.data ?? [], tags: tags.data ?? [],
    people: (people.data ?? []) as unknown as Person[], timeZone: tz,
  };
});

export async function leadViews(): Promise<View[]> {
  const supabase = (await serverSupabase())!;
  const { data } = await supabase.rpc('list_views');
  return (data as unknown as { views: View[] } | null)?.views ?? [];
}
