'use server';

import { redirect } from 'next/navigation';
import { revalidatePath } from 'next/cache';
import { serverSupabase } from '@/lib/supabase/server';
import { settingsFromForm } from '@/lib/console';

// Platform settings (§8.5.10, D216): saved per group with a reason; the database checks each value and audits it.
export async function saveSettings(form: FormData): Promise<void> {
  const supabase = await serverSupabase();
  const group = form.get('group') === 'app' ? 'app' : 'billing';
  let msg = 'Nothing changed.';
  if (supabase) {
    const { data, error } = await supabase.rpc('platform_settings_save', {
      p: settingsFromForm((k) => form.get(k)?.toString() ?? null, group) as never,
      p_reason: String(form.get('reason') ?? ''),
    });
    msg = error ? error.message : data ? `Saved ${data} setting(s).` : msg;
  }
  revalidatePath('/console/settings');
  redirect(`/console/settings?msg=${encodeURIComponent(msg)}`);
}
