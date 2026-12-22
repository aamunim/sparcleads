'use client';

import { useRouter } from 'next/navigation';
import { useEffect, useState } from 'react';
import { useT } from '@/components/console/Lang';
import { browserSupabase } from '@/lib/supabase/browser';

const EMAIL_KEY = 'web_email';

// The same email and password as in the app (D338). The email can be remembered, the password never is.
export default function WebLogin() {
  const t = useT();
  const router = useRouter();
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [show, setShow] = useState(false);
  const [remember, setRemember] = useState(false);
  const [caps, setCaps] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const supabase = browserSupabase();

  useEffect(() => {
    const saved = localStorage.getItem(EMAIL_KEY);
    if (saved) { setEmail(saved); setRemember(true); }
  }, []);

  async function submit(e: React.FormEvent) {
    e.preventDefault();
    if (!supabase) return;
    setBusy(true);
    setError(null);
    const { error } = await supabase.auth.signInWithPassword({ email: email.trim(), password });
    if (error) {
      setBusy(false);
      setError(t(error.message));
      return;
    }
    if (remember) localStorage.setItem(EMAIL_KEY, email.trim());
    else localStorage.removeItem(EMAIL_KEY);
    router.replace('/app');
    router.refresh();
  }

  return (
    <main>
      <h1>{t('Sign in')}</h1>
      {!supabase ? <p>{t('This deployment has no Supabase settings yet.')}</p> : (
        <form onSubmit={submit} className="stack">
          <label>
            {t('Email')}
            <input type="email" autoComplete="username" required value={email} onChange={(e) => setEmail(e.target.value)} />
          </label>
          <label>
            {t('Password')}
            <input
              type={show ? 'text' : 'password'} autoComplete="current-password" required value={password}
              onChange={(e) => setPassword(e.target.value)} onKeyUp={(e) => setCaps(e.getModifierState('CapsLock'))}
            />
          </label>
          {caps && <p className="muted" role="status">{t('Caps Lock is on.')}</p>}
          <label className="check"><input type="checkbox" checked={show} onChange={(e) => setShow(e.target.checked)} /> {t('Show the password')}</label>
          <label className="check"><input type="checkbox" checked={remember} onChange={(e) => setRemember(e.target.checked)} /> {t('Remember my email on this computer')}</label>
          {error && <p role="alert" className="error">{error}</p>}
          <button type="submit" disabled={busy}>{busy ? t('Signing in…') : t('Sign in')}</button>
          <p className="muted">{t('Forgot your password? Use "Forgot password" in the app.')}</p>
        </form>
      )}
    </main>
  );
}
