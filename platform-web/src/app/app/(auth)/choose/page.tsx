import { redirect } from 'next/navigation';
import { AutoSubmit } from '@/components/web/AutoSubmit';
import { StatusPill } from '@/components/console/ui';
import { serverSupabase } from '@/lib/supabase/server';
import { defaultInstitution, enterable, inBangla, type Boot } from '@/lib/web';
import { getWebLang, getPlainT } from '@/lib/webSession';
import { enterInstitution, signOut } from '../../actions';

// Which institution to work in. After signing in the only one, or the last one, opens by itself.
export default async function ChooseInstitution({ searchParams }: { searchParams: Promise<{ error?: string }> }) {
  const t = await getPlainT();
  const lang = await getWebLang();
  const { error } = await searchParams;
  const supabase = await serverSupabase();
  if (!supabase) return <main><p>{t('This deployment has no Supabase settings yet.')}</p></main>;
  const { data: { user } } = await supabase.auth.getUser();
  if (!user) redirect('/app/login');
  const { data } = await supabase.rpc('boot_info');
  const boot = data as unknown as Boot | null;
  const list = boot ? enterable(boot) : [];
  const auto = boot && !boot.current_institution_id && !error ? defaultInstitution(boot) : null;
  if (auto) {
    return (
      <main>
        <p role="status">{t('Loading…')}</p>
        <form action={enterInstitution}>
          <input type="hidden" name="id" value={auto} />
          <AutoSubmit label={t('Go on')} />
        </form>
      </main>
    );
  }
  return (
    <main>
      <h1>{t('Choose an institution')}</h1>
      {error && <p role="alert" className="error">{t(error)}</p>}
      {list.length === 0 && <p>{t('You are not in any institution that is open now. Join one in the app first.')}</p>}
      <div className="stack">
        {list.map((m) => (
          <form key={m.institution_id} action={enterInstitution}>
            <input type="hidden" name="id" value={m.institution_id} />
            <button type="submit" className="secondary" style={{ width: '100%', justifyContent: 'space-between' }}>
              {inBangla(m, lang)}
              {['active', 'trial'].includes(m.institution_status) ? null : <StatusPill status={m.institution_status} />}
            </button>
          </form>
        ))}
      </div>
      <form action={signOut}><button type="submit" className="ghost small">{t('Sign out')}</button></form>
    </main>
  );
}
