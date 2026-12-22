'use server';

import { redirect } from 'next/navigation';
import { revalidatePath } from 'next/cache';
import { serverSupabase } from '@/lib/supabase/server';
import { institutionBack } from '@/lib/consoleUi';
import { getT } from '@/lib/consoleLang';

// Configuration packs (§8.2 item 1): save an institution's setup, apply a pack with overwrite or add-only.

export async function savePack(form: FormData): Promise<void> {
  const t = await getT();
  const supabase = await serverSupabase();
  const inst = String(form.get('institution') ?? '');
  let msg = t('Saved.');
  if (supabase) {
    const { data, error } = await supabase.rpc('platform_pack_save', {
      p_institution: inst,
      p_name: String(form.get('name') ?? ''),
      p_note: String(form.get('note') ?? '') || null,
    });
    msg = error ? t(error.message) : t('Saved {0} v{1}.', data?.name, data?.version);
  }
  revalidatePath('/console/packs');
  redirect(institutionBack(inst, form, msg, 'pack'));
}

export async function applyPack(form: FormData): Promise<void> {
  const t = await getT();
  const supabase = await serverSupabase();
  const pack = String(form.get('pack') ?? '');
  const inst = String(form.get('institution') ?? '');
  let msg = '';
  if (supabase) {
    const { data, error } = await supabase.rpc('platform_pack_apply', {
      p_pack: pack,
      p_institution: inst,
      p_overwrite: form.get('overwrite') === 'on',
      p_reason: String(form.get('reason') ?? ''),
    });
    msg = error ? t(error.message) : t('Applied: {0} added, {1} changed (version {2}).', data?.added, data?.changed, data?.version);
  }
  redirect(`/console/packs?pack=${pack}&inst=${inst}&msg=${encodeURIComponent(msg)}`);
}

export async function deletePack(form: FormData): Promise<void> {
  const supabase = await serverSupabase();
  if (supabase) await supabase.rpc('platform_pack_delete', { p_pack: String(form.get('pack') ?? '') });
  revalidatePath('/console/packs');
}
