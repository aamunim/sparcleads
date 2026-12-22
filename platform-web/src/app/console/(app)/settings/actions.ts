'use server';

import { redirect } from 'next/navigation';
import { revalidatePath } from 'next/cache';
import { serverSupabase } from '@/lib/supabase/server';
import { platformServiceFromForm, settingsFromForm } from '@/lib/console';
import { getT } from '@/lib/consoleLang';

// Platform settings (§8.5.10, D216): saved per group with a reason; the database checks each value and audits it.
export async function saveSettings(form: FormData): Promise<void> {
  const t = await getT();
  const supabase = await serverSupabase();
  const group = form.get('group') === 'app' ? 'app' : 'billing';
  let msg = t('Nothing changed.');
  if (supabase) {
    const { data, error } = await supabase.rpc('platform_settings_save', {
      p: settingsFromForm((k) => form.get(k)?.toString() ?? null, group) as never,
      p_reason: String(form.get('reason') ?? ''),
    });
    msg = error ? t(error.message) : data ? t('Saved {0} setting(s).', data) : msg;
  }
  revalidatePath('/console/settings');
  redirect(`/console/settings?msg=${encodeURIComponent(msg)}`);
}

// The platform's own SMS sender and AI (D321): institutions that use them pay with credits.
export async function savePlatformService(form: FormData): Promise<void> {
  const t = await getT();
  const supabase = await serverSupabase();
  let msg = t('Not saved.');
  if (supabase) {
    const { error } = await supabase.rpc('platform_service_save', {
      p: platformServiceFromForm((k) => form.get(k)?.toString() ?? null) as never,
      p_reason: String(form.get('reason') ?? ''),
    });
    msg = error ? t(error.message) : t('Saved.');
  }
  revalidatePath('/console/settings');
  redirect(`/console/settings?msg=${encodeURIComponent(msg)}`);
}
