'use client';

import { useState } from 'react';
import { optoutView, STOP_ERRORS, type OptoutInfo } from '@/lib/optout';
import { stopMessages } from './stopActions';

const button = {
  display: 'block',
  width: '100%',
  padding: '12px 16px',
  margin: '8px 0',
  borderRadius: 10,
  border: '1px solid #1f6f4a',
  font: 'inherit',
  cursor: 'pointer',
} as const;

// The two stop choices; after a stop the page says what is now stopped.
export default function StopForm({ token, info }: { token: string; info: OptoutInfo }) {
  const [cur, setCur] = useState(info);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const v = optoutView(cur);

  async function stop(all: boolean) {
    setBusy(true);
    setError(null);
    const out = await stopMessages(token, all).catch(() => ({ ok: false, error: 'network' as const }));
    setBusy(false);
    if (!out.ok) return setError(STOP_ERRORS[out.error ?? 'network']);
    setCur({ ...cur, status: all ? 'opted_out_all' : 'opted_out' });
  }

  return (
    <section>
      {v.stopped === 'all' && (
        <p role="status" style={{ background: '#e8f3ec', padding: 12, borderRadius: 10 }}>
          ✓ {v.what} {cur.institution}-এর আর কোনো মেসেজ যাবে না।
          <br />
          <span lang="en">
            ✓ {cur.institution} will not send {v.whatEn} any more messages.
          </span>
        </p>
      )}
      {v.stopped === 'some' && (
        <p role="status" style={{ background: '#e8f3ec', padding: 12, borderRadius: 10 }}>
          ✓ {v.what} প্রচারের মেসেজ বন্ধ। জরুরি তথ্য (যেমন ভর্তি বা টাকার রসিদ) তবু যেতে পারে।
          <br />
          <span lang="en">✓ Promotional messages to {v.whatEn} are stopped. Important notices may still come.</span>
        </p>
      )}
      {v.choices.map((c) => (
        <button
          key={String(c.all)}
          type="button"
          disabled={busy}
          onClick={() => stop(c.all)}
          style={{ ...button, background: c.all ? '#fff' : '#1f6f4a', color: c.all ? '#1f6f4a' : '#fff' }}
        >
          {c.bn}
          <span lang="en" style={{ display: 'block', fontSize: 13, opacity: 0.85 }}>
            {c.en}
          </span>
        </button>
      ))}
      {error && (
        <p role="alert" style={{ color: '#b42318' }}>
          {error}
        </p>
      )}
      <p style={{ fontSize: 13, color: '#555' }}>
        আবার মেসেজ পেতে চাইলে প্রতিষ্ঠানে সরাসরি জানান।
        <br />
        <span lang="en">To get messages again, tell the institution directly.</span>
      </p>
    </section>
  );
}
