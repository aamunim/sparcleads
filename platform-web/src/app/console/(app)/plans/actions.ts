'use server';

import { redirect } from 'next/navigation';
import { revalidatePath } from 'next/cache';
import { serverSupabase } from '@/lib/supabase/server';
import { institutionBack } from '@/lib/consoleUi';
import { PLAN_METERS, modulesFromText, planLimitsFromForm } from '@/lib/console';
import { getT } from '@/lib/consoleLang';

// Plans and limits (§8.2 item 4): a saved plan is a new version; an institution is put on a plan with a reason.

export async function savePlan(form: FormData): Promise<void> {
  const t = await getT();
  const supabase = await serverSupabase();
  let msg = t('Saved.');
  if (supabase) {
    const num = (k: string) => {
      const v = String(form.get(k) ?? '').trim();
      return v === '' ? null : Number(v);
    };
    const { data, error } = await supabase.rpc('platform_plan_save', {
      p_key: String(form.get('key') ?? '').trim(),
      p_name_en: String(form.get('name_en') ?? ''),
      p_name_bn: String(form.get('name_bn') ?? ''),
      p_public: form.get('public') === 'on',
      p_price_monthly: num('price_monthly') as number,
      p_price_yearly: num('price_yearly') as number,
      p_limits: planLimitsFromForm((k) => form.get(k)?.toString() ?? null, PLAN_METERS),
      p_modules: modulesFromText(String(form.get('modules') ?? '')) as string[],
    });
    msg = error ? t(error.message) : t('Saved {0} v{1}.', data?.key, data?.version);
  }
  revalidatePath('/console/plans');
  redirect(`/console/plans?msg=${encodeURIComponent(msg)}`);
}

export async function setPlan(form: FormData): Promise<void> {
  const t = await getT();
  const supabase = await serverSupabase();
  const inst = String(form.get('institution') ?? '');
  let msg = t('Plan set.');
  if (supabase) {
    const renews = String(form.get('renews_at') ?? '');
    const { error } = await supabase.rpc('platform_set_plan', {
      p_institution: inst,
      p_plan_key: String(form.get('plan') ?? ''),
      p_period: String(form.get('period') ?? 'monthly'),
      p_reason: String(form.get('reason') ?? ''),
      p_renews_at: renews ? `${renews}T00:00:00+06:00` : undefined,
    });
    if (error) msg = t(error.message);
  }
  redirect(institutionBack(inst, form, msg));
}

export async function savePack(form: FormData): Promise<void> {
  const t = await getT();
  const supabase = await serverSupabase();
  let msg = t('Pack saved.');
  if (supabase) {
    const { error } = await supabase.rpc('platform_credit_pack_save', {
      p: {
        key: String(form.get('key') ?? '').trim(),
        kind: form.get('kind') === 'ai' ? 'ai' : 'sms',
        credits: Number(form.get('credits') ?? 0),
        price_bdt: Number(form.get('price_bdt') ?? 0),
        name_en: String(form.get('name_en') ?? ''),
        name_bn: String(form.get('name_bn') ?? ''),
        active: form.get('active') === 'on',
        sort: Number(form.get('sort') ?? 0),
      },
    });
    if (error) msg = t(error.message);
  }
  revalidatePath('/console/plans');
  redirect(`/console/plans?msg=${encodeURIComponent(msg)}`);
}

export async function savePlanCredits(form: FormData): Promise<void> {
  const t = await getT();
  const supabase = await serverSupabase();
  let msg = t('Included credits saved.');
  if (supabase) {
    const { error } = await supabase.rpc('platform_plan_credits', {
      p_key: String(form.get('key') ?? ''),
      p_sms: Number(form.get('sms') || 0),
      p_ai: Number(form.get('ai') || 0),
    });
    if (error) msg = t(error.message);
  }
  revalidatePath('/console/plans');
  redirect(`/console/plans?msg=${encodeURIComponent(msg)}`);
}
