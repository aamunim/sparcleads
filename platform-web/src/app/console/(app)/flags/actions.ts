'use server';

import { redirect } from 'next/navigation';
import { revalidatePath } from 'next/cache';
import { serverSupabase } from '@/lib/supabase/server';
import { getT } from '@/lib/consoleLang';

// Feature flags (§8.2 item 5): off / some (percent) / all, per-institution overrides, and a kill switch that wins.

export async function saveFlag(form: FormData): Promise<void> {
  const t = await getT();
  const supabase = await serverSupabase();
  let msg = t('Saved.');
  if (supabase) {
    const { error } = await supabase.rpc('platform_flag_save', {
      p_key: String(form.get('key') ?? '').trim(),
      p_description: String(form.get('description') ?? ''),
      p_state: String(form.get('state') ?? 'off'),
      p_percent: Number(form.get('percent') ?? 0) || 0,
      p_killed: form.get('killed') === 'on',
      p_reason: String(form.get('reason') ?? ''),
    });
    if (error) msg = t(error.message);
  }
  revalidatePath('/console/flags');
  redirect(`/console/flags?msg=${encodeURIComponent(msg)}`);
}

export async function targetFlag(form: FormData): Promise<void> {
  const t = await getT();
  const supabase = await serverSupabase();
  const back = String(form.get('back') ?? '/console/flags');
  let msg = t('Saved.');
  if (supabase) {
    const enabled = String(form.get('enabled') ?? '');
    const { error } = await supabase.rpc('platform_flag_target', {
      p_key: String(form.get('key') ?? ''),
      p_institution: String(form.get('institution') ?? ''),
      p_enabled: (enabled === '' ? null : enabled === 'on') as boolean,
      p_reason: String(form.get('reason') ?? ''),
    });
    if (error) msg = t(error.message);
  }
  revalidatePath('/console/flags');
  redirect(`${back.startsWith('/console/') ? back : '/console/flags'}?msg=${encodeURIComponent(msg)}`);
}

// One role, or one active member by email or phone (D302).
export async function addFlagPerson(form: FormData): Promise<void> {
  const t = await getT();
  const supabase = await serverSupabase();
  let msg = t('Saved.');
  if (supabase) {
    const { error } = await supabase.rpc('platform_flag_person_add', {
      p_key: String(form.get('key') ?? ''),
      p_institution: String(form.get('institution') ?? ''),
      p_role: String(form.get('role') ?? '') || undefined,
      p_member: String(form.get('member') ?? '') || undefined,
      p_reason: String(form.get('reason') ?? ''),
    });
    if (error) msg = t(error.message);
  }
  revalidatePath('/console/flags');
  redirect(`/console/flags?msg=${encodeURIComponent(msg)}`);
}

export async function removeFlagPerson(form: FormData): Promise<void> {
  const t = await getT();
  const supabase = await serverSupabase();
  let msg = t('Removed.');
  if (supabase) {
    const { error } = await supabase.rpc('platform_flag_person_remove', {
      p_id: String(form.get('id') ?? ''),
      p_reason: String(form.get('reason') ?? ''),
    });
    if (error) msg = t(error.message);
  }
  revalidatePath('/console/flags');
  redirect(`/console/flags?msg=${encodeURIComponent(msg)}`);
}
