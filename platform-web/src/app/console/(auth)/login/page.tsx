'use client';

import { useRouter } from 'next/navigation';
import { useState } from 'react';
import { browserSupabase } from '@/lib/supabase/browser';
import { useT } from '@/components/console/Lang';

// Platform staff sign in with email and password, then two-step sign-in (§8.4.1).
export default function ConsoleLogin() {
  const t = useT();
  const router = useRouter();
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const supabase = browserSupabase();

  async function submit(e: React.FormEvent) {
    e.preventDefault();
    if (!supabase) return;
    setBusy(true);
    setError(null);
    const { error } = await supabase.auth.signInWithPassword({ email: email.trim(), password });
    setBusy(false);
    if (error) setError(t(error.message));
    else router.replace('/console/mfa');
  }

  if (!supabase) {
    return (
      <main>
        <h1>{t('Platform console')}</h1>
        <p>{t('This deployment has no Supabase settings yet.')}</p>
      </main>
    );
  }
  return (
    <main>
      <h1>{t('Platform console')}</h1>
      <form onSubmit={submit} className="stack">
        <label>
          {t('Email')}
          <input type="email" autoComplete="username" required value={email} onChange={(e) => setEmail(e.target.value)} />
        </label>
        <label>
          {t('Password')}
          <input type="password" autoComplete="current-password" required value={password} onChange={(e) => setPassword(e.target.value)} />
        </label>
        {error && <p role="alert" className="error">{error}</p>}
        <button type="submit" disabled={busy}>{busy ? t('Signing in…') : t('Sign in')}</button>
      </form>
    </main>
  );
}
