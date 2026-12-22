'use client';

import { useEffect, useRef, useState } from 'react';
import { CustomInput } from '@/app/i/[slug]/[[...page]]/AdmissionForm';
import { fieldGroups, type CustomRaw } from '@/lib/publicForm';
import { FORM_LABELS, formError, formPayload, rawValues, type SelfForm } from '@/lib/selfService';
import { saveForm } from '../actions';

const box: React.CSSProperties = { display: 'block', width: '100%', padding: 10, fontSize: 16, boxSizing: 'border-box' };
const PHONES = new Set(['alt_phone', 'guardian_phone', 'whatsapp']);

// The form with what the office already has; it saves itself every 10 seconds while something changes.
export default function SelfFormView({ token, form }: { token: string; form: SelfForm }) {
  const own = form.custom_fields ?? [];
  const [values, setValues] = useState<Record<string, string>>(form.values ?? {});
  const [raw, setRaw] = useState<CustomRaw>(() => rawValues(form.custom));
  const [sent, setSent] = useState(form.submitted === true);
  const [busy, setBusy] = useState(false);
  const [note, setNote] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);
  const dirty = useRef(false);
  const latest = useRef({ values, raw });
  useEffect(() => {
    latest.current = { values, raw };
  }, [values, raw]);

  useEffect(() => {
    if (sent) return;
    const timer = setInterval(async () => {
      if (!dirty.current || busy) return;
      dirty.current = false;
      const body = formPayload(latest.current.values, own, latest.current.raw, false);
      const out = await saveForm(token, body ?? {}, false);
      if (out.ok) setNote('খসড়া রাখা হয়েছে');
      else {
        dirty.current = out.error === 'network';
        setNote(formError(out.error));
      }
    }, 10_000);
    return () => clearInterval(timer);
    // the fields come from the server once
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [sent, busy, token]);

  async function submit(e: React.FormEvent) {
    e.preventDefault();
    const body = formPayload(values, own, raw, true);
    if (body === null) return setError(formError('number'));
    setBusy(true);
    setError(null);
    const out = await saveForm(token, body, true);
    setBusy(false);
    if (out.ok) {
      dirty.current = false;
      setSent(true);
    } else setError(formError(out.error));
  }

  const change = () => {
    dirty.current = true;
    setNote(null);
  };

  return (
    <form onSubmit={submit}>
      {sent && <p role="status">ফর্ম জমা হয়েছে ✓ কিছু বদলাতে চাইলে অফিসকে বলুন।</p>}
      <fieldset disabled={sent || busy} style={{ border: 0, padding: 0, margin: 0, display: 'grid', gap: 12 }}>
        {(form.fields ?? []).map((f) => (
          <label key={f.key}>
            {(FORM_LABELS[f.key] ?? f.key) + (f.required ? ' *' : '')}
            <input
              style={box}
              type={f.key === 'email' ? 'email' : 'text'}
              inputMode={PHONES.has(f.key) ? 'tel' : undefined}
              maxLength={f.key === 'name' ? 80 : 200}
              value={values[f.key] ?? ''}
              onChange={(e) => {
                change();
                setValues({ ...values, [f.key]: e.target.value });
              }}
            />
          </label>
        ))}
        {fieldGroups(own, raw).map(([title, fields], i) => (
          <div key={i} style={{ display: 'grid', gap: 12 }}>
            {title && <h2 style={{ fontSize: 18, margin: '8px 0 0' }}>{title}</h2>}
            {fields.map((f) => (
              <CustomInput
                key={f.key}
                f={f}
                value={raw[f.key]}
                onChange={(v) => {
                  change();
                  setRaw((r) => ({ ...r, [f.key]: v }));
                }}
              />
            ))}
          </div>
        ))}
        {error && (
          <p role="alert" style={{ color: '#b42318', margin: 0 }}>
            {error}
          </p>
        )}
        {!sent && (
          <>
            <button type="submit" style={{ ...box, background: '#1f6f4a', color: '#fff', border: 0, borderRadius: 8 }}>
              {busy ? 'জমা হচ্ছে…' : 'ফর্ম জমা দিন'}
            </button>
            <small>{note ?? 'লেখার সময় খসড়া নিজে থেকে থেকে যায়। জমা দেওয়ার পর আর বদলানো যাবে না।'}</small>
          </>
        )}
      </fieldset>
    </form>
  );
}
