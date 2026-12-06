'use server';

import { redirect } from 'next/navigation';
import { serverSupabase } from '@/lib/supabase/server';
import { institutionBack } from '@/lib/consoleUi';

// Support mode (§8.2 item 6, §8.4.6): ask the Super Admin for time-limited access, then look or fix with a reason.

export async function requestSupport(form: FormData): Promise<void> {
  const supabase = await serverSupabase();
  const inst = String(form.get('institution') ?? '');
  let msg = 'Asked the Super Admin. Access starts when they allow it.';
  if (supabase) {
    const { error } = await supabase.rpc('platform_support_request', {
      p_institution: inst,
      p_purpose: String(form.get('purpose') ?? ''),
      p_access: String(form.get('access') ?? 'view'),
      p_role: String(form.get('role') ?? 'admin'),
      p_hours: Number(form.get('hours') ?? 4) || 4,
    });
    if (error) msg = error.message;
  }
  redirect(institutionBack(inst, form, msg));
}

export async function supportFix(form: FormData): Promise<void> {
  const supabase = await serverSupabase();
  const inst = String(form.get('institution') ?? '');
  let msg = '';
  let rows: unknown;
  try {
    rows = JSON.parse(String(form.get('rows') ?? ''));
  } catch {
    redirect(`/console/institutions/${inst}/support?msg=${encodeURIComponent('Rows must be a JSON list.')}`);
  }
  if (supabase) {
    const { data, error } = await supabase.rpc('platform_support_fix', {
      p_institution: inst,
      p_part: String(form.get('part') ?? ''),
      p_rows: rows as never,
      p_reason: String(form.get('reason') ?? ''),
    });
    const r = data as { added?: number; changed?: number } | null;
    msg = error ? error.message : `Done: ${r?.added ?? 0} added, ${r?.changed ?? 0} changed. It is in their audit log and setup history.`;
  }
  redirect(`/console/institutions/${inst}/support?msg=${encodeURIComponent(msg)}`);
}
