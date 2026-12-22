'use client';

import Link from 'next/link';
import { useRouter } from 'next/navigation';
import { useRef, useState, useTransition } from 'react';
import { takePayment } from '@/app/app/(in)/leads/payActions';
import { useLang, useT } from '@/components/console/Lang';
import { taka } from '@/lib/consoleUi';
import { EMPTY, isHidden, isRequired, ownFields, type FieldDef, type Rules } from '@/lib/webForm';
import { payCourses, payProblems, type PayInfo, type PayValues } from '@/lib/webPay';
import { Field, OwnInput, unmark } from './FormField';

/** Takes a payment and goes to its receipt. */
export function PayForm({ lead, info, rules, defs }: { lead: string; info: PayInfo; rules: Rules; defs: FieldDef[] }) {
  const t = useT();
  const lang = useLang();
  const router = useRouter();
  const courses = payCourses(info);
  const [v, setV] = useState<PayValues>({ course_id: courses[0]?.id ?? '', amount: '', method: '', txn_id: '', college_receipt_no: '', paid_at: '', note: '', custom: {} });
  const [bad, setBad] = useState<Record<string, string>>({});
  const [error, setError] = useState<string | null>(null);
  const [busy, go] = useTransition();
  const [request] = useState(() => crypto.randomUUID()); // this form is one payment, however often it is sent
  const box = useRef<HTMLFormElement>(null);
  const put = (change: Partial<PayValues>) => setV((x) => ({ ...x, ...change }));
  const course = courses.find((c) => c.id === v.course_id);
  const method = info.methods.find((m) => m.name === v.method);

  const show = (p: Record<string, string>) => {
    setBad(p);
    setError(t('Some fields need a look.'));
    requestAnimationFrame(() => box.current?.querySelector<HTMLElement>('[aria-invalid=true]')?.focus());
  };
  const save = () => {
    if (busy) return;
    const p = payProblems(v, info, rules, defs);
    if (Object.keys(p).length) { show(p); return; }
    setBad({});
    setError(null);
    go(async () => {
      let r: Awaited<ReturnType<typeof takePayment>>;
      try { r = await takePayment({ lead, request, values: v }); } catch { r = { error: t('That did not reach the server. Press again: the money is never taken twice.') }; }
      if ('error' in r) { if (r.fields) show(r.fields); else setError(r.error); return; }
      router.replace(`/app/receipt/${r.id}?lead=${lead}&msg=${encodeURIComponent(t('Payment saved.'))}`);
    });
  };

  return (
    <form ref={box} className="lead-form" noValidate aria-busy={busy} onChange={unmark(setBad)} onSubmit={(e) => { e.preventDefault(); save(); }}>
      <section className="card">
        <div className="fields">
          <Field name="course" label={t('Course')} required bad={bad.course} help={course && t('{0} due', taka(course.due))}>
            {(a) => (
              <select {...a} value={v.course_id} onChange={(e) => put({ course_id: e.target.value })}>
                {courses.map((c) => <option key={c.id} value={c.id}>{(lang === 'bn' && c.name_bn) || c.name}</option>)}
              </select>
            )}
          </Field>
          <Field name="amount" label={t('Amount (৳)')} required bad={bad.amount}>
            {(a) => <input {...a} inputMode="decimal" autoComplete="off" value={v.amount} onChange={(e) => put({ amount: e.target.value })} />}
          </Field>
          <Field name="method" label={t('How it was paid')} required bad={bad.method}>
            {(a) => <select {...a} value={v.method} onChange={(e) => put({ method: e.target.value })}><option value="">{t('Not chosen')}</option>{info.methods.map((m) => <option key={m.name}>{m.name}</option>)}</select>}
          </Field>
          {method?.txn && (
            <Field name="txn_id" label={t('Transaction ID')} required bad={bad.txn_id}>{(a) => <input {...a} autoComplete="off" maxLength={60} value={v.txn_id} onChange={(e) => put({ txn_id: e.target.value })} />}</Field>
          )}
          {info.college_receipt !== 'hide' && (
            <Field name="college_receipt_no" label={t('Own receipt book no.')} required={info.college_receipt === 'required'} bad={bad.college_receipt_no}>
              {(a) => <input {...a} autoComplete="off" maxLength={40} value={v.college_receipt_no} onChange={(e) => put({ college_receipt_no: e.target.value })} />}
            </Field>
          )}
          <Field name="paid_at" label={t('When')} required={false} help={t('Leave empty for now. Up to {0} days back.', info.backdate_days)}>
            {(a) => <input {...a} type="datetime-local" value={v.paid_at} onChange={(e) => put({ paid_at: e.target.value })} />}
          </Field>
          {!isHidden(rules, 'note') && (
            <Field name="note" label={t('Note')} required={isRequired(rules, 'note')} bad={bad.note}>{(a) => <input {...a} autoComplete="off" maxLength={500} value={v.note} onChange={(e) => put({ note: e.target.value })} />}</Field>
          )}
          {ownFields(defs, rules, { ...EMPTY, custom: v.custom }).map((f) => (
            <OwnInput key={f.key} f={f} value={v.custom[f.key] ?? ''} bad={bad[`custom.${f.key}`]} onChange={(x) => setV((s) => ({ ...s, custom: { ...s.custom, [f.key]: x } }))} />
          ))}
        </div>
      </section>
      <div className="form-end">
        {error && <p role="alert" className="error">{error}</p>}
        <button className="btn" disabled={busy}>{busy ? t('Saving…') : t('Save and show the receipt')}</button>
        <Link className="btn ghost" href={`/app/leads/${lead}`}>{t('Cancel')}</Link>
      </div>
    </form>
  );
}
