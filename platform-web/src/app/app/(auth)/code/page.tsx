'use client';

import { useRouter } from 'next/navigation';
import { useEffect, useMemo, useState } from 'react';
import { useT } from '@/components/console/Lang';
import { browserSupabase } from '@/lib/supabase/browser';
import { CODE_ERROR } from '@/lib/web';

type Way = { on: boolean; ready: boolean; to: string | null };
type Ways = { authenticator: boolean; email: Way; sms: Way };
type How = 'totp' | 'email' | 'sms' | 'recovery';
type Enrol = { factorId: string; qr: string; secret: string };

// The second step (§1.26, D247): an authenticator app, a code by email or SMS, or a recovery code; the same rules as in the app.
export default function WebCode() {
  const t = useT();
  const router = useRouter();
  const supabase = useMemo(() => browserSupabase(), []);
  const [ways, setWays] = useState<Ways | null>(null);
  const [factor, setFactor] = useState<string | null>(null);
  const [enrol, setEnrol] = useState<Enrol | null>(null);
  const [how, setHow] = useState<How | null>(null);
  const [sentTo, setSentTo] = useState<string | null>(null);
  const [code, setCode] = useState('');
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  useEffect(() => {
    if (!supabase) return;
    (async () => {
      const { data: aal } = await supabase.auth.mfa.getAuthenticatorAssuranceLevel();
      if (!aal?.currentLevel) return router.replace('/app/login');
      if (aal.currentLevel === 'aal2') return router.replace('/app');
      const [{ data: factors, error: factorError }, { data: w, error: waysError }] = await Promise.all([supabase.auth.mfa.listFactors(), supabase.rpc('mfa_methods')]);
      if (factorError || waysError) return setError(t((factorError ?? waysError)!.message));
      const mine = factors.totp.find((f) => f.status === 'verified')?.id ?? null;
      setFactor(mine);
      if (mine) setHow('totp');
      setWays(w as unknown as Ways);
    })();
  }, [supabase, router, t]);

  const pick = (next: How) => { setHow(next); setCode(''); setError(null); setSentTo(null); };

  async function send(method: 'email' | 'sms') {
    if (!supabase) return;
    pick(method);
    setBusy(true);
    const { data, error } = await supabase.rpc('mfa_send_code', { p_method: method });
    setBusy(false);
    const r = data as { ok: boolean; to?: string; error?: string } | null;
    if (error) setError(t(error.message));
    else if (!r?.ok) setError(t(CODE_ERROR[r?.error ?? ''] ?? CODE_ERROR.not_ready));
    else setSentTo(r.to ?? '');
  }

  async function setUp() {
    if (!supabase) return;
    pick('totp');
    setBusy(true);
    const { data, error } = await supabase.auth.mfa.enroll({ factorType: 'totp', friendlyName: `web-${Date.now()}` });
    setBusy(false);
    if (error) setError(t(error.message));
    else setEnrol({ factorId: data.id, qr: data.totp.qr_code, secret: data.totp.secret });
  }

  async function verify(e: React.FormEvent) {
    e.preventDefault();
    if (!supabase || !how) return;
    setBusy(true);
    setError(null);
    let problem: string | null = null;
    const typed = code.trim();
    if (how === 'totp') {
      const { error } = await supabase.auth.mfa.challengeAndVerify({ factorId: enrol?.factorId ?? factor ?? '', code: typed });
      if (error) problem = 'That code didn\'t work. Check the time on your phone and try again.';
    } else if (how === 'recovery') {
      const { data, error } = await supabase.rpc('use_recovery_code', { p_code: typed });
      if (error) problem = error.message;
      else if (!(data as { ok: boolean }).ok) problem = CODE_ERROR.wrong;
    } else {
      const { data, error } = await supabase.rpc('mfa_verify_code', { p_code: typed });
      const r = data as { ok: boolean; error?: string } | null;
      if (error) problem = error.message;
      else if (!r?.ok) problem = CODE_ERROR[r?.error ?? ''] ?? CODE_ERROR.wrong;
    }
    setBusy(false);
    if (problem) {
      setError(t(problem));
      return;
    }
    router.replace('/app');
    router.refresh();
  }

  if (!supabase) return <main><p>{t('This deployment has no Supabase settings yet.')}</p></main>;
  const canType = how === 'recovery' || (how === 'totp' && (factor || enrol)) || sentTo !== null;
  return (
    <main>
      <h1>{t('Two-step sign-in')}</h1>
      {!ways && !error && <p>{t('Loading…')}</p>}
      {ways && !how && <p>{t('Choose how to get your code.')}</p>}
      {enrol && how === 'totp' && (
        <>
          <p>{t('Scan this code with an authenticator app, then enter the 6-digit code.')}</p>
          {/* eslint-disable-next-line @next/next/no-img-element */}
          <img src={enrol.qr} alt={t('QR code for the authenticator app')} width={180} height={180} style={{ background: '#fff' }} />
          <p>{t('Or type the key:')} <code>{enrol.secret}</code></p>
        </>
      )}
      {factor && how === 'totp' && <p>{t('Enter the code from your authenticator app.')}</p>}
      {sentTo !== null && <p role="status">{t('We sent a code to {0}. It works for 10 minutes.', sentTo)}</p>}
      {canType && (
        <form onSubmit={verify} className="stack">
          <label>
            {how === 'recovery' ? t('Recovery code') : t('6-digit code')}
            <input
              inputMode={how === 'recovery' ? 'text' : 'numeric'} autoComplete="one-time-code" required value={code}
              onChange={(e) => setCode(e.target.value)} key={how}
            />
          </label>
          <button type="submit" disabled={busy}>{t('Verify')}</button>
        </form>
      )}
      {error && <p role="alert" className="error">{error}</p>}
      {ways && (
        <div className="stack">
          {factor && how !== 'totp' && <button type="button" className="secondary" onClick={() => pick('totp')}>{t('Use my authenticator app')}</button>}
          {!factor && !enrol && ways.authenticator && <button type="button" className="secondary" disabled={busy} onClick={setUp}>{t('Set up an authenticator app')}</button>}
          {(['email', 'sms'] as const).map((m) => ways[m].on && ways[m].ready && (
            <button key={m} type="button" className="secondary" disabled={busy} onClick={() => send(m)}>
              {m === 'email' ? t('Send a code to {0}', ways[m].to) : t('Send an SMS to {0}', ways[m].to)}
            </button>
          ))}
          {how !== 'recovery' && <button type="button" className="ghost" onClick={() => pick('recovery')}>{t('Use a recovery code')}</button>}
        </div>
      )}
      <p><a href="/app/choose">{t('Another institution, or sign out')}</a></p>
    </main>
  );
}
