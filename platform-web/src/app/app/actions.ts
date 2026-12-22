'use server';

import { redirect } from 'next/navigation';
import { serverSupabase } from '@/lib/supabase/server';

export async function signOut() {
  const supabase = await serverSupabase();
  await supabase?.auth.signOut({ scope: 'local' });
  redirect('/app/login');
}

export async function enterInstitution(form: FormData) {
  const supabase = await serverSupabase();
  const id = String(form.get('id') ?? '');
  if (!supabase || !id) redirect('/app/choose');
  const { error } = await supabase.rpc('switch_institution', { p_institution_id: id });
  redirect(error ? `/app/choose?error=${encodeURIComponent(error.message)}` : '/app');
}
