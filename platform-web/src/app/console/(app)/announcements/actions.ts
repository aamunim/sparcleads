'use server';

import { redirect } from 'next/navigation';
import { revalidatePath } from 'next/cache';
import { serverSupabase } from '@/lib/supabase/server';
import { announcementFromForm } from '@/lib/console';
import { getT } from '@/lib/consoleLang';

// Announcements (§8.4.7): save a draft or live one, end one now.

export async function saveAnnouncement(form: FormData): Promise<void> {
  const t = await getT();
  const supabase = await serverSupabase();
  let msg = t('Saved.');
  if (supabase) {
    const id = String(form.get('id') ?? '') || null;
    const { error } = await supabase.rpc('platform_announcement_save', {
      p_id: id as string,
      p: announcementFromForm((k) => form.getAll(k).map(String)) as never,
    });
    if (error) msg = t(error.message);
  }
  revalidatePath('/console/announcements');
  redirect(`/console/announcements?msg=${encodeURIComponent(msg)}`);
}

export async function endAnnouncement(form: FormData): Promise<void> {
  const supabase = await serverSupabase();
  if (supabase) await supabase.rpc('platform_announcement_end', { p_id: String(form.get('id') ?? '') });
  revalidatePath('/console/announcements');
}
