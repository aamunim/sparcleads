'use server';

import { redirect } from 'next/navigation';
import { revalidatePath } from 'next/cache';
import { serverSupabase } from '@/lib/supabase/server';
import { getT } from '@/lib/consoleLang';

// Platform admins (§8.4.10): add or change by email, remove. They enrol TOTP at their first sign-in.

export async function setAdmin(form: FormData): Promise<void> {
  const t = await getT();
  const supabase = await serverSupabase();
  let msg = t('Saved. They set up two-step sign-in the first time they open the console.');
  if (supabase) {
    const { error } = await supabase.rpc('platform_admin_set', {
      p_email: String(form.get('email') ?? ''),
      p_role: String(form.get('role') ?? 'read_only'),
      p_name: String(form.get('name') ?? '') || undefined,
    });
    if (error) msg = t(error.message);
  }
  revalidatePath('/console/admins');
  redirect(`/console/admins?msg=${encodeURIComponent(msg)}`);
}

export async function removeAdmin(form: FormData): Promise<void> {
  const t = await getT();
  const supabase = await serverSupabase();
  let msg = t('Removed.');
  if (supabase) {
    const { error } = await supabase.rpc('platform_admin_remove', { p_user: String(form.get('user') ?? '') });
    if (error) msg = t(error.message);
  }
  revalidatePath('/console/admins');
  redirect(`/console/admins?msg=${encodeURIComponent(msg)}`);
}
