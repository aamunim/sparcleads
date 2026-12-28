'use client';

import { useState } from 'react';
import { usePageLang, useSay } from '@/components/PageLang';
import { stepError } from '@/lib/selfService';
import { startPayment } from './actions';

// "Pay ৳X": makes (or finds) the payment link and opens its page, where the gateway button is.
export default function PayButton({ token, amount }: { token: string; amount: string }) {
  const w = useSay();
  const lang = usePageLang();
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  async function go() {
    setBusy(true);
    setError(null);
    const r = await startPayment(token).catch(() => ({ ok: false, error: 'network', url: undefined }));
    if (r.ok && r.url) {
      window.location.assign(r.url);
      // somebody who comes back with the Back button finds the button working
      setTimeout(() => setBusy(false), 3000);
      return;
    }
    setBusy(false);
    setError(stepError(r.error, lang));
  }

  return (
    <>
      <button
        type="button"
        onClick={go}
        disabled={busy}
        style={{ width: '100%', padding: 12, fontSize: 16, background: '#1f6f4a', color: '#fff', border: 0, borderRadius: 8 }}
      >
        {busy ? w('একটু অপেক্ষা করুন…', 'One moment…') : w(`${amount} পরিশোধ করুন`, `Pay ${amount}`)}
      </button>
      {error && (
        <p role="alert" style={{ color: '#b42318' }}>
          {error}
        </p>
      )}
    </>
  );
}
