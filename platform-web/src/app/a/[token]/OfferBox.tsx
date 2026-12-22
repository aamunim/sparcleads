'use client';

import { useRouter } from 'next/navigation';
import { useState } from 'react';
import { stepError } from '@/lib/selfService';
import { answerOffer } from './actions';

const box: React.CSSProperties = { display: 'block', width: '100%', padding: 10, fontSize: 16, boxSizing: 'border-box' };

// Accept the offer with the full name typed, or decline it with a reason. Either is final here.
export default function OfferBox({ token }: { token: string }) {
  const router = useRouter();
  const [mode, setMode] = useState<'accept' | 'decline'>('accept');
  const [text, setText] = useState('');
  const [agreed, setAgreed] = useState(false);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const accept = mode === 'accept';

  async function send(e: React.FormEvent) {
    e.preventDefault();
    setBusy(true);
    setError(null);
    const r = await answerOffer(token, accept, text).catch(() => ({ ok: false, error: 'network' }));
    setBusy(false);
    if (r.ok) router.refresh();
    else setError(stepError(r.error));
  }

  function change(to: 'accept' | 'decline') {
    setMode(to);
    setText('');
    setError(null);
  }

  return (
    <form onSubmit={send} style={{ display: 'grid', gap: 10 }}>
      <label>
        {accept ? 'আপনার পুরো নাম লিখুন' : 'কেন ভর্তি হচ্ছেন না?'}
        <input style={box} value={text} maxLength={accept ? 80 : 200} onChange={(e) => setText(e.target.value)} />
      </label>
      {accept && (
        <label style={{ display: 'flex', flexDirection: 'row', gap: 8, alignItems: 'flex-start' }}>
          <input type="checkbox" checked={agreed} onChange={(e) => setAgreed(e.target.checked)} />
          <span>আমি ভর্তির প্রস্তাবটি পড়েছি এবং নিচ্ছি।</span>
        </label>
      )}
      {error && (
        <p role="alert" style={{ color: '#b42318', margin: 0 }}>
          {error}
        </p>
      )}
      <button
        type="submit"
        style={{ ...box, background: accept ? '#1f6f4a' : '#b42318', color: '#fff', border: 0, borderRadius: 8 }}
        disabled={busy || text.trim() === '' || (accept && !agreed)}
      >
        {accept ? 'ভর্তির প্রস্তাব নিচ্ছি' : 'প্রস্তাব ফিরিয়ে দিচ্ছি'}
      </button>
      <button type="button" style={{ ...box, border: 0, background: 'transparent', color: '#1f6f4a' }} disabled={busy} onClick={() => change(accept ? 'decline' : 'accept')}>
        {accept ? 'ভর্তি হতে চাই না' : 'ফিরে যান'}
      </button>
    </form>
  );
}
