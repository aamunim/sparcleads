'use client';

import { useState, type FormEvent } from 'react';
import { DELETE_ERRORS, type DeleteOutcome, type RequestOutcome } from '@/lib/accountDeletion';
import { askDeletion, deleteNow } from './actions';

const Label = ({ bn, en }: { bn: string; en: string }) => (
  <span>
    {bn} <span lang="en" className="muted">{en}</span>
  </span>
);

// Two routes (§1.10): sign in and delete now, or "I can't sign in".
export default function DeleteForm() {
  const [way, setWay] = useState<'signin' | 'request'>('signin');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<{ bn: string; en: string } | null>(null);
  const [done, setDone] = useState<'deleted' | 'sent' | null>(null);

  async function submit(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const f = new FormData(e.currentTarget);
    const get = (k: string) => String(f.get(k) ?? '');
    setBusy(true);
    setError(null);
    let out: DeleteOutcome | RequestOutcome;
    try {
      out = way === 'signin'
        ? await deleteNow({ email: get('email'), password: get('password'), reason: get('reason'), confirm: get('confirm') })
        : await askDeletion({ name: get('name'), contact: get('contact'), note: get('note') });
    } catch {
      out = { ok: false, error: 'network' };
    }
    setBusy(false);
    if (out.ok) return setDone(way === 'signin' ? 'deleted' : 'sent');
    setError(out.error === 'refused' ? { bn: out.message, en: '' } : DELETE_ERRORS[out.error]);
  }

  if (done === 'deleted') {
    return (
      <p role="status">
        ✅ আপনার অ্যাকাউন্ট মুছে গেছে। এখন অ্যাপটি আনইনস্টল করতে পারেন।
        <br />
        <span lang="en">Your account is deleted. You can uninstall the app.</span>
      </p>
    );
  }
  if (done === 'sent') {
    return (
      <p role="status">
        📨 অনুরোধ পাঠানো হয়েছে। সাধারণত ৭ দিনের মধ্যে অ্যাকাউন্টটি মুছে দেওয়া হয়।
        <br />
        <span lang="en">Request sent. The account is usually deleted within 7 days.</span>
      </p>
    );
  }

  return (
    <>
      <div className="row" role="group" aria-label="Way">
        {(['signin', 'request'] as const).map((w) => (
          <button
            key={w}
            type="button"
            aria-pressed={way === w}
            style={way === w ? undefined : { background: 'transparent', color: 'var(--fg)', border: '1px solid var(--muted)' }}
            onClick={() => {
              setWay(w);
              setError(null);
            }}
          >
            {w === 'signin' ? 'সাইন-ইন করে মুছুন · Sign in' : 'সাইন-ইন পারছি না · I can’t sign in'}
          </button>
        ))}
      </div>
      {/* a new form per route, so one route's answers are never sent with the other */}
      <form key={way} className="stack" onSubmit={submit} style={{ marginTop: 16 }}>
        {way === 'signin' ? (
          <>
            <label><Label bn="ইমেইল" en="Email" /><input name="email" type="email" autoComplete="username" required /></label>
            <label><Label bn="পাসওয়ার্ড" en="Password" /><input name="password" type="password" autoComplete="current-password" required /></label>
            <label><Label bn="কেন চলে যাচ্ছেন? (ঐচ্ছিক)" en="Why are you leaving? (optional)" /><input name="reason" maxLength={500} /></label>
            <label><Label bn="নিশ্চিত করতে DELETE লিখুন" en="Type DELETE to confirm" /><input name="confirm" autoComplete="off" required /></label>
          </>
        ) : (
          <>
            <label><Label bn="আপনার নাম" en="Your name" /><input name="name" maxLength={120} required /></label>
            <label><Label bn="অ্যাকাউন্টের ইমেইল বা ফোন" en="Email or phone of the account" /><input name="contact" minLength={5} maxLength={120} required /></label>
            <label><Label bn="আর কিছু (ঐচ্ছিক)" en="Anything to add (optional)" /><input name="note" maxLength={500} /></label>
          </>
        )}
        {error && (
          <p role="alert" className="error">
            {error.bn}
            {error.en && (
              <>
                <br />
                <span lang="en">{error.en}</span>
              </>
            )}
          </p>
        )}
        <button type="submit" disabled={busy} className={way === 'signin' ? 'danger' : undefined}>
          {way === 'signin' ? 'চিরতরে মুছে ফেলুন · Delete for ever' : 'অনুরোধ পাঠান · Send the request'}
        </button>
      </form>
    </>
  );
}
