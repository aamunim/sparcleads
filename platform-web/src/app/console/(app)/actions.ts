'use server';

import { revalidatePath } from 'next/cache';
import { headers } from 'next/headers';
import { inviteUrl } from '@/lib/console';
import { getT } from '@/lib/consoleLang';
import { serverSupabase } from '@/lib/supabase/server';

export type CreateState = { error?: string; inviteLink?: string; code?: string; institutionId?: string };

// Create and invite (§8.4.5).
export async function createInstitution(_prev: CreateState, form: FormData): Promise<CreateState> {
  const supabase = await serverSupabase();
  if (!supabase) return { error: (await getT())('This deployment has no Supabase settings yet.') };
  const { data, error } = await supabase.rpc('platform_create_institution', {
    p_name: String(form.get('name') ?? ''),
    p_slug: String(form.get('slug') ?? ''),
    p_owner_email: String(form.get('owner_email') ?? ''),
    p_owner_name: String(form.get('owner_name') ?? '') || null,
    p_name_bn: String(form.get('name_bn') ?? '') || null,
  });
  if (error) return { error: (await getT())(error.message) };
  const h = await headers();
  const origin = `${h.get('x-forwarded-proto') ?? 'https'}://${h.get('host')}`;
  revalidatePath('/console');
  return { inviteLink: inviteUrl(origin, data.path), code: data.code, institutionId: data.institution_id };
}

export type SuspendState = { error?: string; status?: string };

export async function setSuspended(_prev: SuspendState, form: FormData): Promise<SuspendState> {
  const supabase = await serverSupabase();
  if (!supabase) return { error: (await getT())('This deployment has no Supabase settings yet.') };
  const id = String(form.get('id'));
  const { data, error } = await supabase.rpc('platform_set_suspended', {
    p_id: id,
    p_suspended: form.get('suspend') === 'true',
    p_reason: String(form.get('reason') ?? ''),
  });
  if (error) return { error: (await getT())(error.message) };
  revalidatePath(`/console/institutions/${id}`);
  return { status: data as string };
}
