'use client';

import Link from 'next/link';
import { useRouter } from 'next/navigation';
import { useEffect, useRef, useState, useTransition } from 'react';
import { admit, batchesOf, nextRef } from '@/app/app/(in)/leads/admitActions';
import { useLang, useT } from '@/components/console/Lang';
import { admitCourses, admitProblems, canChoose, type AdmitInfo, type AdmitValues, type Batch } from '@/lib/webAdmit';
import { EMPTY, isHidden, isRequired, ownFields, type FieldDef, type Rules } from '@/lib/webForm';
import { Field, OwnInput, unmark } from './FormField';

export function AdmitForm({ lead, info, rules, defs, own, first, missing }: {
  lead: string; info: AdmitInfo; rules: Rules; defs: FieldDef[]; own: Record<string, string>; first: { course: string; batches: Batch[] }; missing: number;
}) {
  const t = useT();
  const lang = useLang();
  const router = useRouter();
  const [v, setV] = useState<AdmitValues>({ course_id: first.course, batch_id: '', section_id: '', admitted_at: '', student_ref: '', note: '', custom: own });
  const [batches, setBatches] = useState<Batch[]>(first.batches);
  const [next, setNext] = useState<{ ref?: string; message?: string }>({});
  const [bad, setBad] = useState<Record<string, string>>({});
  const [error, setError] = useState<string | null>(null);
  const [busy, go] = useTransition();
  const [looking, look] = useTransition();
  const box = useRef<HTMLFormElement>(null);
  const put = (change: Partial<AdmitValues>) => setV((x) => ({ ...x, ...change }));
  const batch = batches.find((b) => b.id === v.batch_id);
  const year = info.year?.id ?? null;

  const { course_id: course, batch_id: batchId, section_id: section } = v;
  useEffect(() => {
    if (info.id_mode !== 'auto' || info.kept_ref || !course) return;
    let live = true;
    nextRef(course, batchId, section).then((r) => { if (live) setNext(r); }, () => {});
    return () => { live = false; };
  }, [course, batchId, section, info.id_mode, info.kept_ref]);

  const choose = (id: string) => {
    put({ course_id: id, batch_id: '', section_id: '' });
    setBatches([]);
    look(async () => { setBatches(await batchesOf(id, year).catch(() => [])); });
  };
  const show = (p: Record<string, string>) => {
    setBad(p);
    setError(t('Some fields need a look.'));
    requestAnimationFrame(() => box.current?.querySelector<HTMLElement>('[aria-invalid=true]')?.focus());
  };
  const save = () => {
    if (busy || looking) return;
    const p = admitProblems(v, info, batches, rules, defs);
    if (Object.keys(p).length) { show(p); return; }
    setBad({});
    setError(null);
    go(async () => {
      let r: Awaited<ReturnType<typeof admit>>;
      try { r = await admit({ lead, values: v }); } catch { r = { error: t('That did not reach the server. Check the internet and try again.') }; }
      if ('error' in r) { if (r.fields) show(r.fields); else setError(r.error); return; }
      router.replace(`/app/leads/${lead}?msg=${encodeURIComponent(r.done)}`);
    });
  };
  const seats = (b: Batch) => (b.status === 'closed' ? t('closed') : b.left === null ? '' : b.left > 0 ? t('{0} seats left', b.left) : b.taken < (b.seat_capacity ?? 0) ? t('kept for others') : t('full'));

  return (
    <form ref={box} className="lead-form" noValidate aria-busy={busy} onChange={unmark(setBad)} onSubmit={(e) => { e.preventDefault(); save(); }}>
      {missing > 0 && info.papers_on_admit !== 'allow' && (
        <p role="status" className="same" style={{ margin: 0 }}>
          {info.papers_on_admit === 'block' ? t('{0} needed papers are missing. Tick them on the lead first.', missing) : t('{0} needed papers are missing. You can still admit.', missing)}
        </p>
      )}
      <section className="card">
        <div className="fields">
          <Field name="course" label={t('Course')} required bad={bad.course}>
            {(a) => (
              <select {...a} value={v.course_id} onChange={(e) => choose(e.target.value)}>
                <option value="">{t('Not chosen')}</option>
                {admitCourses(info).map((c) => {
                  const branch = info.branches?.find((b) => b.id === c.branch_id)?.name;
                  return <option key={c.id} value={c.id}>{(lang === 'bn' && c.name_bn) || c.name}{branch && ` · ${branch}`}</option>;
                })}
              </select>
            )}
          </Field>
          {(batches.length > 0 || info.batch_required) && (
            <Field name="batch" label={t('Batch')} required={info.batch_required} bad={bad.batch} help={looking ? t('Looking…') : !batches.length ? t('This class has no batch yet.') : null}>
              {(a) => (
                <select {...a} value={v.batch_id} disabled={looking} onChange={(e) => put({ batch_id: e.target.value, section_id: '' })}>
                  <option value="">{t('Not chosen')}</option>
                  {batches.map((b) => <option key={b.id} value={b.id} disabled={!canChoose(b, info)}>{[b.name, seats(b)].filter(Boolean).join(' · ')}</option>)}
                </select>
              )}
            </Field>
          )}
          {!!batch?.sections.length && (
            <Field name="section" label={t('Section')} required bad={bad.section}>
              {(a) => (
                <select {...a} value={v.section_id} onChange={(e) => put({ section_id: e.target.value })}>
                  <option value="">{t('Not chosen')}</option>
                  {batch.sections.map((s) => <option key={s.id} value={s.id} disabled={s.left === 0 && !info.allow_overbooking}>{[s.name, s.left === null ? '' : s.left > 0 ? t('{0} seats left', s.left) : t('full')].filter(Boolean).join(' · ')}</option>)}
                </select>
              )}
            </Field>
          )}
          {info.id_mode !== 'off' && (
            <Field
              name="student_ref" label={t('Student ID')} required={info.id_mode === 'manual' && !info.kept_ref} bad={bad.student_ref}
              help={info.kept_ref ? t('Leave empty to keep {0}.', info.kept_ref) : next.message ?? (next.ref ? t('Leave empty and it will be {0}.', next.ref) : null)}
            >
              {(a) => <input {...a} autoComplete="off" maxLength={40} value={v.student_ref} onChange={(e) => put({ student_ref: e.target.value })} />}
            </Field>
          )}
          {!isHidden(rules, 'admitted_at') && (
            <Field name="admitted_at" label={t('When')} required={false} help={t('Leave empty for now.')}>{(a) => <input {...a} type="datetime-local" value={v.admitted_at} onChange={(e) => put({ admitted_at: e.target.value })} />}</Field>
          )}
          {!isHidden(rules, 'note') && (
            <Field name="note" label={t('Note')} required={isRequired(rules, 'note')} bad={bad.note}>{(a) => <input {...a} autoComplete="off" maxLength={1000} value={v.note} onChange={(e) => put({ note: e.target.value })} />}</Field>
          )}
          {ownFields(defs, rules, { ...EMPTY, custom: v.custom }).map((f) => (
            <OwnInput key={f.key} f={f} value={v.custom[f.key] ?? ''} bad={bad[`custom.${f.key}`]} onChange={(x) => setV((s) => ({ ...s, custom: { ...s.custom, [f.key]: x } }))} />
          ))}
        </div>
      </section>
      <div className="form-end">
        {error && <p role="alert" className="error">{error}</p>}
        <button className="btn" disabled={busy || looking}>{busy ? t('Saving…') : t('Mark admitted')}</button>
        <Link className="btn ghost" href={`/app/leads/${lead}`}>{t('Cancel')}</Link>
      </div>
    </form>
  );
}
