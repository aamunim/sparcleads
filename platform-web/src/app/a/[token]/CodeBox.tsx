'use client';

import { useRouter } from 'next/navigation';
import { useState } from 'react';
import { codeError } from '@/lib/selfService';
import { requestCode, verifyCode } from './actions';

type Props = { token: string; targets: { key: string; masked: string }[] };

const box: React.CSSProperties = { display: 'block', width: '100%', padding: 10, fontSize: 16, boxSizing: 'border-box' };

// Unlock this browser: choose a masked number, get a 6-digit code by SMS, type it.
export default function CodeBox({ token, targets }: Props) {
  const router = useRouter();
  const [target, setTarget] = useState(targets[0]?.key ?? '');
  const [sentTo, setSentTo] = useState<string | null>(null);
  const [code, setCode] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  if (targets.length === 0) {
    return <p>এই আবেদনে কোনো মোবাইল নম্বর নেই। অনুগ্রহ করে অফিসে আসুন।</p>;
  }

  async function send() {
    setBusy(true);
    setError(null);
    const r = await requestCode(token, target);
    setBusy(false);
    if (r.ok) setSentTo(r.masked ?? '');
    else setError(codeError(r.error));
  }

  async function check(e: React.FormEvent) {
    e.preventDefault();
    setBusy(true);
    setError(null);
    const r = await verifyCode(token, code);
    setBusy(false);
    if (r.ok) router.refresh();
    else setError(codeError(r.error));
  }

  return (
    <div style={{ display: 'grid', gap: 10 }}>
      {error && (
        <p role="alert" style={{ color: '#b42318', margin: 0 }}>
          {error}
        </p>
      )}
      {sentTo === null ? (
        <>
          <label>
            কোন নম্বরে কোড যাবে
            <select style={box} value={target} onChange={(e) => setTarget(e.target.value)}>
              {targets.map((t) => (
                <option key={t.key} value={t.key}>
                  {t.masked}
                </option>
              ))}
            </select>
          </label>
          <button type="button" style={box} disabled={busy} onClick={send}>
            কোড পাঠান
          </button>
        </>
      ) : (
        <form onSubmit={check} style={{ display: 'grid', gap: 10 }}>
          <span>{sentTo} নম্বরে ৬ অঙ্কের কোড পাঠানো হয়েছে।</span>
          <input
            style={box}
            inputMode="numeric"
            autoComplete="one-time-code"
            maxLength={6}
            value={code}
            onChange={(e) => setCode(e.target.value)}
            aria-label="কোড"
          />
          <button type="submit" style={box} disabled={busy}>
            খুলুন
          </button>
          <button type="button" style={{ ...box, background: 'transparent', border: 0, color: '#1f6f4a' }} onClick={() => setSentTo(null)}>
            আবার কোড চান
          </button>
        </form>
      )}
    </div>
  );
}
