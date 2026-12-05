'use server';

import { redirect } from 'next/navigation';
import { revalidatePath } from 'next/cache';
import { serverSupabase } from '@/lib/supabase/server';
import { couponFromForm } from '@/lib/console';

// Billing (§8.5, D215): confirm a bank transfer, adjust an institution's dates, and coupons. Every change needs a reason
// and is written to the platform audit log by the database.

export async function confirmPayment(form: FormData): Promise<void> {
  const supabase = await serverSupabase();
  let msg = 'Marked paid.';
  if (supabase) {
    const { error } = await supabase.rpc('platform_billing_confirm', {
      p_invoice: String(form.get('invoice') ?? ''),
      p_reference: String(form.get('reference') ?? ''),
      p_reason: String(form.get('reason') ?? ''),
    });
    if (error) msg = error.message;
  }
  revalidatePath('/console/billing');
  redirect(`/console/billing?msg=${encodeURIComponent(msg)}`);
}

export async function adjustBilling(form: FormData): Promise<void> {
  const supabase = await serverSupabase();
  const inst = String(form.get('institution') ?? '');
  let msg = 'Done.';
  if (supabase) {
    const invoice = String(form.get('invoice') ?? '');
    const { error } = await supabase.rpc('platform_billing_adjust', {
      p_institution: inst,
      p_kind: String(form.get('kind') ?? ''),
      p_days: Number(form.get('days') ?? 0),
      p_reason: String(form.get('reason') ?? ''),
      p_invoice: invoice || undefined,
    });
    if (error) msg = error.message;
  }
  redirect(`/console/institutions/${inst}?msg=${encodeURIComponent(msg)}`);
}

export async function saveCoupon(form: FormData): Promise<void> {
  const supabase = await serverSupabase();
  let msg = 'Coupon saved.';
  if (supabase) {
    const { error } = await supabase.rpc('platform_coupon_save', { p: couponFromForm((k) => form.get(k)?.toString() ?? null) });
    if (error) msg = error.message;
  }
  revalidatePath('/console/billing');
  redirect(`/console/billing?msg=${encodeURIComponent(msg)}`);
}
