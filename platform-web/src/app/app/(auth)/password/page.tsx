'use client';

import { useRouter } from 'next/navigation';
import { useEffect, useMemo, useState } from 'react';
import { useT } from '@/components/console/Lang';
import { browserSupabase } from '@/lib/supabase/browser';
import { passwordProblem } from '@/lib/web';

// A new password: asked for when the institution set a first one or the old one ran out, and open to everyone from the menu.
export default function WebPassword() {
  const t = useT();
  const router = useRouter();
  const supabase = useMemo(() => browserSupabase(), []);
  const [password, setPassword] = useState('');
  const [again, setAgain] = useState('');
  const [others, setOthers] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  useEffect(() => {
    if (!supabase) return;
    (async () => {
      const { data: aal } = await supabase.auth.mfa.getAuthenticatorAssuranceLevel();
      if (!aal?.currentLevel) router.replace('/app/login');
      // with an authenticator the password changes only after its code
      else if (aal.nextLevel === 'aal2' && aal.currentLevel !== 'aal2') router.replace('/app/code');
    })();
  }, [supabase, router]);

  async function submit(e: React.FormEvent) {
    e.preventDefault();
    if (!supabase) return;
    if (password !== again) return setError(t('The two passwords are not the same.'));
    setBusy(true);
    setError(null);
    const { data, error: checkError } = await supabase.rpc('password_check', { p_password: password });
    const problem = checkError ? [checkError.message] as [string] : passwordProblem(data as Parameters<typeof passwordProblem>[0]);
    if (problem) {
      setBusy(false);
      return setError(t(...problem));
    }
    const { error: authError } = await supabase.auth.updateUser({ password });
    const { error: doneError } = authError ? { error: null } : await supabase.rpc('password_changed', { p_sign_out_others: others });
    setBusy(false);
    if (authError ?? doneError) return setError(t((authError ?? doneError)!.message));
    router.replace('/app');
    router.refresh();
  }

  return (
    <main>
      <h1>{t('Choose a new password')}</h1>
      <form onSubmit={submit} className="stack">
        <label>
          {t('New password')}
          <input type="password" autoComplete="new-password" required value={password} onChange={(e) => setPassword(e.target.value)} />
        </label>
        <label>
          {t('The same again')}
          <input type="password" autoComplete="new-password" required value={again} onChange={(e) => setAgain(e.target.value)} />
        </label>
        <label className="check"><input type="checkbox" checked={others} onChange={(e) => setOthers(e.target.checked)} /> {t('Sign out my other phones and computers')}</label>
        {error && <p role="alert" className="error">{error}</p>}
        <button type="submit" disabled={busy}>{t('Save password')}</button>
      </form>
      <p><a href="/app">{t('Back')}</a></p>
    </main>
  );
}
