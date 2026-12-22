'use server';

import { redirect } from 'next/navigation';
import { revalidatePath } from 'next/cache';
import { serverSupabase } from '@/lib/supabase/server';
import { institutionBack } from '@/lib/consoleUi';
import { couponFromForm } from '@/lib/console';
import { getT } from '@/lib/consoleLang';

// Billing (§8.5, D215): confirm a bank transfer, adjust an institution's dates, and coupons. Every change needs a reason
// and is written to the platform audit log by the database.

export async function confirmPayment(form: FormData): Promise<void> {
  const t = await getT();
  const supabase = await serverSupabase();
  let msg = t('Marked paid.');
  if (supabase) {
    const { error } = await supabase.rpc('platform_billing_confirm', {
      p_invoice: String(form.get('invoice') ?? ''),
      p_reference: String(form.get('reference') ?? ''),
      p_reason: String(form.get('reason') ?? ''),
    });
    if (error) msg = t(error.message);
  }
  revalidatePath('/console/billing');
  redirect(`/console/billing?msg=${encodeURIComponent(msg)}`);
}

export async function adjustBilling(form: FormData): Promise<void> {
  const t = await getT();
  const supabase = await serverSupabase();
  const inst = String(form.get('institution') ?? '');
  let msg = t('Done.');
  if (supabase) {
    const invoice = String(form.get('invoice') ?? '');
    const { error } = await supabase.rpc('platform_billing_adjust', {
      p_institution: inst,
      p_kind: String(form.get('kind') ?? ''),
      p_days: Number(form.get('days') ?? 0),
      p_reason: String(form.get('reason') ?? ''),
      p_invoice: invoice || undefined,
    });
    if (error) msg = t(error.message);
  }
  redirect(institutionBack(inst, form, msg));
}

export async function saveCoupon(form: FormData): Promise<void> {
  const t = await getT();
  const supabase = await serverSupabase();
  let msg = t('Coupon saved.');
  if (supabase) {
    const { error } = await supabase.rpc('platform_coupon_save', { p: couponFromForm((k) => form.get(k)?.toString() ?? null) });
    if (error) msg = t(error.message);
  }
  revalidatePath('/console/billing');
  redirect(`/console/billing?msg=${encodeURIComponent(msg)}`);
}

export async function discountInvoice(form: FormData): Promise<void> {
  const t = await getT();
  const supabase = await serverSupabase();
  let msg = t('Discount added.');
  if (supabase) {
    const { error } = await supabase.rpc('platform_invoice_discount', {
      p_invoice: String(form.get('invoice') ?? ''),
      p_amount: Number(form.get('amount') ?? 0),
      p_reason: String(form.get('reason') ?? ''),
    });
    if (error) msg = t(error.message);
  }
  revalidatePath('/console/billing');
  redirect(`/console/billing?msg=${encodeURIComponent(msg)}`);
}

export async function writeOffInvoice(form: FormData): Promise<void> {
  const t = await getT();
  const supabase = await serverSupabase();
  let msg = t('Written off.');
  if (supabase) {
    const { data, error } = await supabase.rpc('platform_invoice_write_off', {
      p_invoice: String(form.get('invoice') ?? ''),
      p_reason: String(form.get('reason') ?? ''),
    });
    msg = error ? t(error.message) : t('Written off with credit note {0}.', data);
  }
  revalidatePath('/console/billing');
  redirect(`/console/billing?msg=${encodeURIComponent(msg)}`);
}

export async function refundPayment(form: FormData): Promise<void> {
  const t = await getT();
  const supabase = await serverSupabase();
  let msg = t('Refunded.');
  if (supabase) {
    const { data, error } = await supabase.rpc('platform_payment_refund', {
      p_payment: String(form.get('payment') ?? ''),
      p_amount: Number(form.get('amount') ?? 0),
      p_reason: String(form.get('reason') ?? ''),
      p_reference: String(form.get('reference') ?? '') || undefined,
    });
    msg = error ? t(error.message) : t('Refund recorded as credit note {0}. Pay it back by hand if no gateway did.', data);
  }
  revalidatePath('/console/billing');
  redirect(`/console/billing?msg=${encodeURIComponent(msg)}`);
}

// Sends the refund to bKash or SSLCommerz (D324). The billing-worker function does it; the page shows how it went.
export async function refundThroughGateway(form: FormData): Promise<void> {
  const t = await getT();
  const supabase = await serverSupabase();
  let msg = t('Not sent.');
  if (supabase) {
    const { error } = await supabase.rpc('platform_gateway_refund', {
      p_payment: String(form.get('payment') ?? ''),
      p_amount: Number(form.get('amount') ?? 0),
      p_reason: String(form.get('reason') ?? ''),
    });
    msg = error ? t(error.message) : t('Sent to the gateway. Reload in a minute to see the answer.');
  }
  revalidatePath('/console/billing');
  redirect(`/console/billing?msg=${encodeURIComponent(msg)}`);
}

export async function resolveGatewayRefund(form: FormData): Promise<void> {
  const t = await getT();
  const supabase = await serverSupabase();
  let msg = t('Not saved.');
  if (supabase) {
    const went = form.get('went') === 'yes';
    const { data, error } = await supabase.rpc('platform_gateway_refund_resolve', {
      p_id: String(form.get('refund') ?? ''),
      p_went: went,
      p_reference: String(form.get('reference') ?? ''),
      p_reason: String(form.get('reason') ?? ''),
    });
    msg = error ? t(error.message) : went ? t('Recorded as credit note {0}.', data) : t('Closed: no money went back. You can send it again.');
  }
  revalidatePath('/console/billing');
  redirect(`/console/billing?msg=${encodeURIComponent(msg)}`);
}
