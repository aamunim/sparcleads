'use client';

import { useRouter } from 'next/navigation';
import { useState } from 'react';
import { bnNumber, stepError } from '@/lib/selfService';
import { bookSlot, cancelSlot } from './actions';

/** The times come as ready text from the server, so the page reads the same on every phone. */
export type TestView = {
  key: string;
  name: string;
  booked: { when: string; where: string; card: string; slot: string | null; canChange: boolean; canCancel: boolean } | null;
  calendar: string | null;
  slots: { key: string; when: string; where: string; left: number }[];
};

const line: React.CSSProperties = {
  display: 'flex',
  justifyContent: 'space-between',
  alignItems: 'center',
  gap: 10,
  width: '100%',
  padding: '10px 12px',
  margin: '6px 0',
  border: '1px solid #cfd8d3',
  borderRadius: 8,
  background: '#fff',
  color: '#1b1b1b',
  fontSize: 16,
  textAlign: 'left',
};
const link: React.CSSProperties = { border: 0, background: 'transparent', color: '#1f6f4a', fontSize: 16, padding: '8px 0', textDecoration: 'underline' };

// The admission test: pick a time, see it, move it or give it back.
export default function TestList({ token, tests }: { token: string; tests: TestView[] }) {
  const router = useRouter();
  const [busy, setBusy] = useState(false);
  const [moving, setMoving] = useState<string | null>(null);
  const [error, setError] = useState<{ key: string; text: string } | null>(null);

  async function run(key: string, go: () => Promise<{ ok: boolean; error?: string }>) {
    setBusy(true);
    setError(null);
    const r = await go().catch(() => ({ ok: false, error: 'network' }));
    setBusy(false);
    if (r.ok) setMoving(null);
    else setError({ key, text: stepError(r.error) });
    // the seats left may have changed either way
    router.refresh();
  }

  return (
    <>
      {tests.map((t) => {
        const b = t.booked;
        const pick = !b || moving === t.key;
        const slots = t.slots.filter((s) => s.key !== b?.slot);
        return (
          <div key={t.key} style={{ marginBottom: 14 }}>
            <strong>{t.name}</strong>
            {b && (
              <div style={{ background: '#eef6f1', borderRadius: 8, padding: '10px 12px', margin: '6px 0' }}>
                <div>✓ {b.when}</div>
                {b.where && <div>📍 {b.where}</div>}
                <div>প্রবেশপত্র নম্বর: {b.card}</div>
                {t.calendar && (
                  <a href={`data:text/calendar;charset=utf-8,${encodeURIComponent(t.calendar)}`} download="admission-test.ics">
                    ক্যালেন্ডারে রাখুন
                  </a>
                )}
              </div>
            )}
            {error?.key === t.key && (
              <p role="alert" style={{ color: '#b42318' }}>
                {error.text}
              </p>
            )}
            {pick &&
              slots.map((s) => (
                <button
                  key={s.key}
                  type="button"
                  style={{ ...line, opacity: s.left === 0 ? 0.5 : 1 }}
                  disabled={busy || s.left === 0}
                  onClick={() => run(t.key, () => bookSlot(token, s.key))}
                >
                  <span>
                    {s.when}
                    {s.where && <small style={{ display: 'block' }}>{s.where}</small>}
                  </span>
                  <span style={{ whiteSpace: 'nowrap' }}>{s.left === 0 ? 'আসন নেই' : `${bnNumber(s.left)}টি আসন`}</span>
                </button>
              ))}
            {pick && slots.length === 0 && <p>এখন বেছে নেওয়ার মতো আর কোনো সময় নেই।</p>}
            {b?.canChange && (
              <div style={{ display: 'flex', gap: 18 }}>
                {moving === t.key ? (
                  <button type="button" style={link} disabled={busy} onClick={() => setMoving(null)}>
                    থাক, বদলাব না
                  </button>
                ) : (
                  <button type="button" style={link} disabled={busy} onClick={() => setMoving(t.key)}>
                    সময় বদলান
                  </button>
                )}
                {b.canCancel && (
                  <button
                    type="button"
                    style={{ ...link, color: '#b42318' }}
                    disabled={busy}
                    onClick={() => {
                      if (window.confirm('এই সময়টি বাতিল করবেন?')) void run(t.key, () => cancelSlot(token, t.key));
                    }}
                  >
                    বাতিল করুন
                  </button>
                )}
              </div>
            )}
          </div>
        );
      })}
    </>
  );
}
