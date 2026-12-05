'use client';

import { useEffect, useState } from 'react';
import {
  bdMobile,
  CALL_TIMES,
  collegeName,
  EDUCATION,
  errorText,
  rpcHeaders,
  rpcUrl,
  validate,
  type FormFields,
  type FormInfo,
} from '@/lib/publicForm';

type Props = { slug: string; info: FormInfo; refCode: string | null };

async function rpc(name: string, body: unknown): Promise<Record<string, unknown> | null> {
  const url = rpcUrl(name);
  if (!url) return null;
  try {
    const res = await fetch(url, { method: 'POST', headers: rpcHeaders(), body: JSON.stringify(body) });
    if (!res.ok) return null;
    const text = await res.text();
    return text ? (JSON.parse(text) as Record<string, unknown>) : {};
  } catch {
    return null;
  }
}

function initials(name: string): string {
  return name
    .split(/\s+/)
    .filter(Boolean)
    .slice(0, 2)
    .map((w) => w[0])
    .join('')
    .toUpperCase();
}

const box: React.CSSProperties = { display: 'block', width: '100%', padding: 10, fontSize: 16, boxSizing: 'border-box' };

function Chips({ options, value, onPick }: { options: readonly string[]; value: string; onPick: (v: string) => void }) {
  return (
    <div style={{ display: 'flex', flexWrap: 'wrap', gap: 6 }}>
      {options.map((o) => (
        <button
          key={o}
          type="button"
          onClick={() => onPick(value === o ? '' : o)}
          aria-pressed={value === o}
          style={{
            padding: '6px 12px',
            borderRadius: 16,
            border: '1px solid #888',
            background: value === o ? '#1f6f4a' : 'transparent',
            color: value === o ? '#fff' : 'inherit',
          }}
        >
          {o}
        </button>
      ))}
    </div>
  );
}

// The light Bangla admission page (spec §6.3 14.3): who invited you, three steps, the form, thanks.
export default function AdmissionForm({ slug, info, refCode }: Props) {
  const courses = info.courses ?? [];
  const [f, setF] = useState<FormFields>({
    name: '',
    phone: '',
    course_id: courses.length === 1 ? courses[0].id : '',
    education: '',
    call_time: '',
    area: '',
    note: '',
  });
  const [trap, setTrap] = useState('');
  const [error, setError] = useState<string | null>(null);
  const [phoneHint, setPhoneHint] = useState(false);
  const [busy, setBusy] = useState(false);
  const [done, setDone] = useState(false);
  const [verify, setVerify] = useState<{ id: string; masked: string } | null>(null);
  const [code, setCode] = useState('');
  const college = collegeName(info);
  const inviter = info.inviter;

  // one open per browser visit
  useEffect(() => {
    if (!refCode) return;
    const key = `refer-open:${refCode.toUpperCase()}`;
    try {
      if (sessionStorage.getItem(key)) return;
      sessionStorage.setItem(key, '1');
    } catch {
      // private windows still count
    }
    void rpc('public_refer_open', { p_slug: slug, p_code: refCode });
  }, [slug, refCode]);

  const set = (k: keyof FormFields) => (v: string) => setF((o) => ({ ...o, [k]: v }));

  async function send(e: React.FormEvent) {
    e.preventDefault();
    const bad = validate(f, info);
    if (bad) {
      setError(errorText(bad));
      return;
    }
    setBusy(true);
    setError(null);
    const out = await rpc('public_submit', {
      p_form_token: info.form_token,
      p_fields: { ...f, phone: bdMobile(f.phone), ref: refCode ?? undefined },
      p_honeypot: trap || null,
      p_device_hash: null,
    });
    setBusy(false);
    if (!out) return setError(errorText('network'));
    if (out.ok !== true) return setError(errorText(out.error as string));
    if (out.need_code) return setVerify({ id: out.verification_id as string, masked: out.masked as string });
    setDone(true);
  }

  async function sendCode(e: React.FormEvent) {
    e.preventDefault();
    if (!verify) return;
    setBusy(true);
    const out = await rpc('public_verify_code', { p_verification_id: verify.id, p_code: code.trim() });
    setBusy(false);
    if (!out) return setError(errorText('network'));
    if (out.ok !== true) return setError(errorText('wrong_code'));
    setDone(true);
  }

  if (done) {
    return (
      <section lang="bn">
        <h2>ধন্যবাদ! আপনার তথ্য আমরা পেয়েছি।</h2>
        <p>
          {college}-এর একজন প্রতিনিধি {f.call_time && f.call_time !== 'যেকোনো সময়' ? `${f.call_time}য়` : 'শীঘ্রই'} আপনাকে কল
          করবেন।
        </p>
        {info.phone && (
          <p>
            <a href={`tel:${info.phone}`}>📞 এখনই কলেজে কল করুন ({info.phone})</a>
          </p>
        )}
        {info.address && <p>📍 {info.address}</p>}
      </section>
    );
  }

  return (
    <section lang="bn" style={{ maxWidth: 480 }}>
      {inviter?.name && (
        <div style={{ display: 'flex', gap: 12, alignItems: 'center', margin: '12px 0' }}>
          <span
            aria-hidden
            style={{
              width: 44,
              height: 44,
              borderRadius: 22,
              background: '#1f6f4a',
              color: '#fff',
              display: 'grid',
              placeItems: 'center',
              fontWeight: 700,
            }}
          >
            {initials(inviter.name)}
          </span>
          <div>
            <strong>
              {inviter.name} আপনাকে {college}-তে আমন্ত্রণ জানিয়েছেন
            </strong>
            {inviter.info && <div style={{ opacity: 0.75 }}>{inviter.info}</div>}
          </div>
        </div>
      )}
      <ol>
        <li>নিচের ফর্মটি পূরণ করুন</li>
        <li>আমাদের প্রতিনিধি আপনাকে কল করবেন</li>
        <li>কলেজে এসে ভর্তি নিশ্চিত করুন</li>
      </ol>
      {error && (
        <p role="alert" style={{ color: '#b42318' }}>
          {error}
        </p>
      )}
      {verify ? (
        <form onSubmit={sendCode}>
          <p>{verify.masked} নম্বরে একটি ৬ অঙ্কের কোড পাঠানো হয়েছে।</p>
          <input
            style={box}
            inputMode="numeric"
            maxLength={6}
            value={code}
            onChange={(e) => setCode(e.target.value)}
            aria-label="কোড"
          />
          <button type="submit" disabled={busy} style={{ ...box, marginTop: 12 }}>
            নিশ্চিত করুন
          </button>
        </form>
      ) : (
        <form onSubmit={send} style={{ display: 'grid', gap: 12 }}>
          <label>
            পুরো নাম *
            <input style={box} value={f.name} maxLength={80} onChange={(e) => set('name')(e.target.value)} />
          </label>
          <label>
            মোবাইল নম্বর *
            <input
              style={box}
              inputMode="tel"
              placeholder="01XXXXXXXXX"
              value={f.phone}
              onChange={(e) => set('phone')(e.target.value)}
              onBlur={() => setPhoneHint(f.phone !== '' && !bdMobile(f.phone))}
            />
            {phoneHint && <span style={{ color: '#b42318' }}>{errorText('phone')}</span>}
          </label>
          {courses.length > 0 && (
            <label>
              কোর্স *
              <select style={box} value={f.course_id} onChange={(e) => set('course_id')(e.target.value)}>
                {courses.length > 1 && <option value="">বেছে নিন</option>}
                {courses.map((c) => (
                  <option key={c.id} value={c.id}>
                    {c.name_bn || c.name}
                  </option>
                ))}
              </select>
            </label>
          )}
          <div>
            বর্তমান শিক্ষা
            <Chips options={EDUCATION} value={f.education} onPick={set('education')} />
          </div>
          <div>
            কখন কল করলে সুবিধা
            <Chips options={CALL_TIMES} value={f.call_time} onPick={set('call_time')} />
          </div>
          <label>
            এলাকা
            <input
              style={box}
              placeholder="যেমন: মিরপুর, ঢাকা"
              maxLength={80}
              value={f.area}
              onChange={(e) => set('area')(e.target.value)}
            />
          </label>
          <label>
            প্রশ্ন বা নোট
            <textarea style={box} rows={3} maxLength={500} value={f.note} onChange={(e) => set('note')(e.target.value)} />
          </label>
          <input
            tabIndex={-1}
            autoComplete="off"
            aria-hidden
            value={trap}
            onChange={(e) => setTrap(e.target.value)}
            style={{ position: 'absolute', left: -9999, width: 1, height: 1 }}
            name="website"
          />
          <button type="submit" disabled={busy} style={{ ...box, background: '#1f6f4a', color: '#fff', border: 0 }}>
            {busy ? 'পাঠানো হচ্ছে…' : 'পাঠান'}
          </button>
        </form>
      )}
    </section>
  );
}
