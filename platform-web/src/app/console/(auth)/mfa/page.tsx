'use client';

import { useRouter } from 'next/navigation';
import { useEffect, useState } from 'react';
import { browserSupabase } from '@/lib/supabase/browser';
import { useT } from '@/components/console/Lang';

type Enrol = { factorId: string; qr: string; secret: string };

// Mandatory TOTP for platform staff (§8.4.1): set it up once, then enter a code at every sign-in.
export default function ConsoleMfa() {
  const t = useT();
  const router = useRouter();
  const supabase = browserSupabase();
  const [factorId, setFactorId] = useState<string | null>(null);
  const [enrol, setEnrol] = useState<Enrol | null>(null);
  const [code, setCode] = useState('');
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    if (!supabase) return;
    (async () => {
      const { data: aal } = await supabase.auth.mfa.getAuthenticatorAssuranceLevel();
      if (aal?.currentLevel === 'aal2') {
        router.replace('/console');
        return;
      }
      const { data, error } = await supabase.auth.mfa.listFactors();
      if (error) {
        router.replace('/console/login');
        return;
      }
      const verified = data.totp.find((f) => f.status === 'verified');
      if (verified) {
        setFactorId(verified.id);
        return;
      }
      const res = await supabase.auth.mfa.enroll({ factorType: 'totp', friendlyName: `console-${Date.now()}` });
      if (res.error) setError(res.error.message);
      else setEnrol({ factorId: res.data.id, qr: res.data.totp.qr_code, secret: res.data.totp.secret });
    })();
  }, [supabase, router]);

  async function verify(e: React.FormEvent) {
    e.preventDefault();
    const id = enrol?.factorId ?? factorId;
    if (!supabase || !id) return;
    setError(null);
    const { error } = await supabase.auth.mfa.challengeAndVerify({ factorId: id, code: code.trim() });
    if (error) setError(t('That code didn\'t work. Check the time on your phone and try again.'));
    else router.replace('/console');
  }

  if (!supabase) return <main><p>{t('This deployment has no Supabase settings yet.')}</p></main>;
  return (
    <main>
      <h1>{t('Two-step sign-in')}</h1>
      {enrol && (
        <>
          <p>{t('Scan this code with an authenticator app, then enter the 6-digit code.')}</p>
          {/* eslint-disable-next-line @next/next/no-img-element */}
          <img src={enrol.qr} alt="Authenticator QR code" width={180} height={180} />
          <p>{t('Or type the key:')} <code>{enrol.secret}</code></p>
        </>
      )}
      {(enrol || factorId) && (
        <form onSubmit={verify} className="stack">
          <label>
            {t('6-digit code')}
            <input inputMode="numeric" autoComplete="one-time-code" pattern="[0-9]{6}" required value={code} onChange={(e) => setCode(e.target.value)} />
          </label>
          {error && <p role="alert" className="error">{error}</p>}
          <button type="submit">{t('Verify')}</button>
        </form>
      )}
      {!enrol && !factorId && !error && <p>{t('Loading…')}</p>}
      {error && !enrol && !factorId && <p role="alert" className="error">{error}</p>}
    </main>
  );
}
