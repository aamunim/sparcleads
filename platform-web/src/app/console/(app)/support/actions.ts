'use server';

import { revalidatePath } from 'next/cache';
import { serverSupabase } from '@/lib/supabase/server';
import { supportReplyArgs } from '@/lib/console';

// Support inbox (§8.1, §8.4): replies, topic status and crash reports. Plain form posts; errors come back in the URL.

export async function sendReply(form: FormData): Promise<void> {
  const supabase = await serverSupabase();
  const user = String(form.get('chat_user') ?? '');
  const args = supportReplyArgs(form);
  if (supabase && args) {
    await supabase.rpc('chat_send', args);
  }
  revalidatePath(`/console/support/${user}`);
}

export async function setTopicStatus(form: FormData): Promise<void> {
  const supabase = await serverSupabase();
  const user = String(form.get('chat_user') ?? '');
  if (supabase) {
    await supabase.rpc('chat_topic_status', { p_topic: String(form.get('topic')), p_status: String(form.get('status')) });
  }
  revalidatePath(`/console/support/${user}`);
  revalidatePath('/console/support');
}

export async function solveCrash(form: FormData): Promise<void> {
  const supabase = await serverSupabase();
  if (supabase) {
    await supabase.rpc('solve_crash', { p_id: String(form.get('id')), p_solved: form.get('solved') === 'true' });
  }
  revalidatePath('/console/crashes');
}

/** My own switch: an email when someone writes to support (D380). */
export async function setSupportMail(form: FormData): Promise<void> {
  const supabase = await serverSupabase();
  if (supabase) await supabase.rpc('support_mail_set', { p_on: form.get('on') === 'true' });
  revalidatePath('/console/support');
}
