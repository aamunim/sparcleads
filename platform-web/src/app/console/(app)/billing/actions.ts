'use server';

import { redirect } from 'next/navigation';
import { revalidatePath } from 'next/cache';
import { serverSupabase } from '@/lib/supabase/server';
import { institutionBack } from '@/lib/consoleUi';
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
  redirect(institutionBack(inst, form, msg));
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

export async function discountInvoice(form: FormData): Promise<void> {
  const supabase = await serverSupabase();
  let msg = 'Discount added.';
  if (supabase) {
    const { error } = await supabase.rpc('platform_invoice_discount', {
      p_invoice: String(form.get('invoice') ?? ''),
      p_amount: Number(form.get('amount') ?? 0),
      p_reason: String(form.get('reason') ?? ''),
    });
    if (error) msg = error.message;
  }
  revalidatePath('/console/billing');
  redirect(`/console/billing?msg=${encodeURIComponent(msg)}`);
}

export async function writeOffInvoice(form: FormData): Promise<void> {
  const supabase = await serverSupabase();
  let msg = 'Written off.';
  if (supabase) {
    const { data, error } = await supabase.rpc('platform_invoice_write_off', {
      p_invoice: String(form.get('invoice') ?? ''),
      p_reason: String(form.get('reason') ?? ''),
    });
    msg = error ? error.message : `Written off with credit note ${data}.`;
  }
  revalidatePath('/console/billing');
  redirect(`/console/billing?msg=${encodeURIComponent(msg)}`);
}

export async function refundPayment(form: FormData): Promise<void> {
  const supabase = await serverSupabase();
  let msg = 'Refunded.';
  if (supabase) {
    const { data, error } = await supabase.rpc('platform_payment_refund', {
      p_payment: String(form.get('payment') ?? ''),
      p_amount: Number(form.get('amount') ?? 0),
      p_reason: String(form.get('reason') ?? ''),
      p_reference: String(form.get('reference') ?? '') || undefined,
    });
    msg = error ? error.message : `Refund recorded as credit note ${data}. Pay it back by hand if no gateway did.`;
  }
  revalidatePath('/console/billing');
  redirect(`/console/billing?msg=${encodeURIComponent(msg)}`);
}

// Sends the refund to bKash or SSLCommerz (D324). The billing-worker function does it; the page shows how it went.
export async function refundThroughGateway(form: FormData): Promise<void> {
  const supabase = await serverSupabase();
  let msg = 'Not sent.';
  if (supabase) {
    const { error } = await supabase.rpc('platform_gateway_refund', {
      p_payment: String(form.get('payment') ?? ''),
      p_amount: Number(form.get('amount') ?? 0),
      p_reason: String(form.get('reason') ?? ''),
    });
    msg = error ? error.message : 'Sent to the gateway. Reload in a minute to see the answer.';
  }
  revalidatePath('/console/billing');
  redirect(`/console/billing?msg=${encodeURIComponent(msg)}`);
}

export async function resolveGatewayRefund(form: FormData): Promise<void> {
  const supabase = await serverSupabase();
  let msg = 'Not saved.';
  if (supabase) {
    const went = form.get('went') === 'yes';
    const { data, error } = await supabase.rpc('platform_gateway_refund_resolve', {
      p_id: String(form.get('refund') ?? ''),
      p_went: went,
      p_reference: String(form.get('reference') ?? ''),
      p_reason: String(form.get('reason') ?? ''),
    });
    msg = error ? error.message : went ? `Recorded as credit note ${data}.` : 'Closed: no money went back. You can send it again.';
  }
  revalidatePath('/console/billing');
  redirect(`/console/billing?msg=${encodeURIComponent(msg)}`);
}
