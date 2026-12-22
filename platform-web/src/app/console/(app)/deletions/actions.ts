'use server';

import { redirect } from 'next/navigation';
import { serverSupabase } from '@/lib/supabase/server';
import { institutionBack } from '@/lib/consoleUi';
import { getT } from '@/lib/consoleLang';

// Four-eyes delete (§8.4.5): one admin asks, another approves within 48 hours.
export async function requestDelete(form: FormData): Promise<void> {
  const t = await getT();
  const supabase = await serverSupabase();
  const inst = String(form.get('institution') ?? '');
  let msg = t('Delete request sent. Another platform admin has to approve it within 48 hours.');
  if (supabase) {
    const { error } = await supabase.rpc('platform_delete_request', {
      p_institution: inst,
      p_name_confirm: String(form.get('name_confirm') ?? ''),
      p_reason: String(form.get('reason') ?? ''),
    });
    if (error) msg = t(error.message);
  }
  redirect(institutionBack(inst, form, msg));
}

export async function decideDelete(form: FormData): Promise<void> {
  const t = await getT();
  const supabase = await serverSupabase();
  const approve = form.get('decision') === 'approve';
  let msg = approve ? t('Deleted. The certificate is in the audit log.') : t('Request closed.');
  if (supabase) {
    const { error } = await supabase.rpc('platform_delete_decide', {
      p_request: String(form.get('request') ?? ''),
      p_approve: approve,
      p_note: String(form.get('note') ?? '') || undefined,
    });
    if (error) msg = t(error.message);
  }
  redirect(`/console/deletions?msg=${encodeURIComponent(msg)}`);
}

// A request made without signing in (§1.10, D300).
export async function decideAccountDeletion(form: FormData): Promise<void> {
  const t = await getT();
  const supabase = await serverSupabase();
  const remove = form.get('decision') === 'delete';
  let msg = remove ? t('The account is deleted.') : t('Request closed.');
  if (supabase) {
    const id = String(form.get('request') ?? '');
    // whose photo to remove after deleting (D301)
    const { data: list } = await supabase.rpc('platform_account_deletions');
    const user = ((list ?? []) as unknown as { id: string; user_id: string | null }[]).find((r) => r.id === id)?.user_id;
    const { error } = await supabase.rpc('platform_account_deletion_decide', {
      p_id: id,
      p_delete: remove,
      p_note: String(form.get('note') ?? '') || undefined,
    });
    if (error) msg = t(error.message);
    else if (remove && user) await supabase.storage.from('avatars').remove([`${user}/photo.jpg`]);
  }
  redirect(`/console/deletions?msg=${encodeURIComponent(msg)}`);
}

// Break-glass (§8.4.6): one hour of support access without the owner's yes, when a Platform owner has turned it on.
export async function breakGlass(form: FormData): Promise<void> {
  const t = await getT();
  const supabase = await serverSupabase();
  const inst = String(form.get('institution') ?? '');
  let msg = t('Emergency access is open for one hour. The owners have been told.');
  if (supabase) {
    const { error } = await supabase.rpc('platform_break_glass', {
      p_institution: inst,
      p_access: String(form.get('access') ?? 'view'),
      p_reason: String(form.get('reason') ?? ''),
    });
    if (error) msg = t(error.message);
  }
  redirect(institutionBack(inst, form, msg));
}

export async function setBreakGlass(form: FormData): Promise<void> {
  const t = await getT();
  const supabase = await serverSupabase();
  const on = form.get('on') === 'true';
  let msg = on ? t('Break-glass is on.') : t('Break-glass is off.');
  if (supabase) {
    const { error } = await supabase.rpc('platform_break_glass_set', { p_on: on, p_reason: String(form.get('reason') ?? '') });
    if (error) msg = t(error.message);
  }
  redirect(`/console/settings?msg=${encodeURIComponent(msg)}`);
}
