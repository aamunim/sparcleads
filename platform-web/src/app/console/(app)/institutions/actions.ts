'use server';

import { redirect } from 'next/navigation';
import { serverSupabase } from '@/lib/supabase/server';

// Bulk "Extend trial" on the list (§8.4.3) and internal notes (§8.4.4). Each institution is audited on its own.
export async function bulkExtendTrial(form: FormData): Promise<void> {
  const supabase = await serverSupabase();
  const ids = form.getAll('id').map(String).filter((v) => /^[0-9a-f-]{36}$/i.test(v));
  const days = Number(form.get('days') ?? 0);
  const reason = String(form.get('reason') ?? '');
  let done = 0;
  const errors: string[] = [];
  if (supabase) {
    for (const id of ids) {
      const { error } = await supabase.rpc('platform_billing_adjust', { p_institution: id, p_kind: 'extend_trial', p_days: days, p_reason: reason });
      if (error) errors.push(error.message);
      else done += 1;
    }
  }
  const msg = `Extended ${done} of ${ids.length}.${errors.length ? ` ${[...new Set(errors)].join(' ')}` : ''}`;
  redirect(`/console?msg=${encodeURIComponent(msg)}`);
}

export async function addNote(form: FormData): Promise<void> {
  const supabase = await serverSupabase();
  const inst = String(form.get('institution') ?? '');
  let msg = 'Note added.';
  if (supabase) {
    const { error } = await supabase.rpc('platform_note_add', { p_institution: inst, p_body: String(form.get('body') ?? '') });
    if (error) msg = error.message;
  }
  redirect(`/console/institutions/${inst}?msg=${encodeURIComponent(msg)}`);
}

// Credit adjustment (§8.5.6): a positive number adds credits, a negative one takes them away. Audited with the reason.
export async function adjustCredits(form: FormData): Promise<void> {
  const supabase = await serverSupabase();
  const inst = String(form.get('institution') ?? '');
  let msg = 'Credits adjusted.';
  if (supabase) {
    const { error } = await supabase.rpc('platform_credit_adjust', {
      p_institution: inst,
      p_kind: String(form.get('kind') ?? 'sms'),
      p_delta: Number(form.get('delta') ?? 0),
      p_reason: String(form.get('reason') ?? ''),
    });
    if (error) msg = error.message;
  }
  redirect(`/console/institutions/${inst}?msg=${encodeURIComponent(msg)}`);
}
