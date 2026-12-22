'use client';

import Link from 'next/link';
import { useRouter } from 'next/navigation';
import { useEffect, useRef, useState, useTransition, type HTMLInputTypeAttribute, type ReactNode } from 'react';
import { findSame, saveLead, type Same, type Saved } from '@/app/app/(in)/leads/formActions';
import { useLang, useT } from '@/components/console/Lang';
import { bdMobile } from '@/lib/publicForm';
import { isHidden, isRequired, nextValues, ownFields, problems, sectionsOf, type FieldDef, type Rules, type Values } from '@/lib/webForm';

type Option = { id: string; name: string };
type TextKey = { [K in keyof Values]: Values[K] extends string ? K : never }[keyof Values];

/** Add or edit a lead; the institution's layout decides what is shown and needed. */
export function LeadForm({ start: first, rules, defs, courses, sources, branches, edit }: {
  start: Values; rules: Rules; defs: FieldDef[]; courses: Option[]; sources: Option[]; branches: Option[];
  edit?: { id: string; version: number; sourceFixed: boolean };
}) {
  const t = useT();
  const lang = useLang();
  const router = useRouter();
  const [v, setV] = useState(first);
  const [bad, setBad] = useState<Record<string, string>>({});
  const [error, setError] = useState<string | null>(null);
  const [same, setSame] = useState<Same[]>([]);
  const [anyway, setAnyway] = useState(false);
  const [saved, setSaved] = useState<{ id: string; name: string } | null>(null);
  const [busy, go] = useTransition();
  const request = useRef('');
  const box = useRef<HTMLFormElement>(null);
  const has = { courses: courses.length > 0, branches: branches.length > 1 };
  const put = (change: Partial<Values>) => setV((x) => ({ ...x, ...change }));

  // Who already has this number: asked half a second after the typing stops.
  const wa = v.whatsapp_same ? '' : v.whatsapp_number.trim();
  const user = v.whatsapp_same ? '' : v.whatsapp_username.trim();
  const phone = bdMobile(v.phone) ?? '';
  const except = edit?.id ?? null;
  useEffect(() => {
    let live = true;
    const timer = setTimeout(async () => {
      const found = phone || wa || user ? await findSame(phone, wa, user, except).catch(() => []) : [];
      if (live) { setSame(found); setAnyway(false); }
    }, 500);
    return () => { live = false; clearTimeout(timer); };
  }, [phone, wa, user, except]);

  const show = (p: Record<string, string>) => {
    setBad(p);
    setError(t('Some fields need a look.'));
    requestAnimationFrame(() => box.current?.querySelector<HTMLElement>('[aria-invalid=true]')?.focus());
  };
  const save = (next: boolean) => {
    if (busy) return;
    const p = problems(v, rules, defs, has);
    if (Object.keys(p).length) { show(p); return; }
    setBad({});
    setError(null);
    if (!edit && same.length && !anyway) { setError(t('Somebody already has this number. Look at them, or choose to save anyway.')); return; }
    request.current ||= crypto.randomUUID(); // the same save sent twice makes one lead
    go(async () => {
      let r: Saved;
      try { r = await saveLead({ values: v, request: request.current, anyway, lead: edit && { id: edit.id, version: edit.version } }); } catch { r = { error: t('That did not reach the server. Check the internet and try again.') }; }
      if ('same' in r) { setSame(r.same); setError(t('Somebody already has this number. Look at them, or choose to save anyway.')); return; }
      if ('error' in r) { if (r.fields) show(r.fields); else setError(r.error); return; }
      request.current = '';
      if (next) {
        setSaved({ id: r.id, name: v.name.trim() });
        setV(nextValues(v));
        setSame([]);
        box.current?.querySelector<HTMLInputElement>('[name=name]')?.focus();
      } else router.replace(`/app/leads/${r.id}?msg=${encodeURIComponent(edit ? t('Saved.') : t('Lead added.'))}`);
    });
  };

  const field = (key: string, label: string, required: boolean, control: (a: { id: string; 'aria-invalid': boolean; 'aria-describedby'?: string }) => ReactNode, help?: string | null) => {
    const id = `f-${key}`;
    const p = bad[key];
    return (
      <div className="field" key={key}>
        <label htmlFor={id}>{label}{required && <span className="need" title={t('Needed')}> *</span>}</label>
        {control({ id, 'aria-invalid': !!p, 'aria-describedby': p || help ? `${id}-note` : undefined })}
        {(p || help) && <span id={`${id}-note`} className={p ? 'error' : 'muted'}>{p ? t(p) : help}</span>}
      </div>
    );
  };
  const text = (key: TextKey, label: string, o: { type?: HTMLInputTypeAttribute; required?: boolean; hint?: string; max?: number } = {}) =>
    field(key, label, !!o.required, (a) => <input {...a} name={key} type={o.type ?? 'text'} value={v[key]} placeholder={o.hint} maxLength={o.max} autoComplete="off" onChange={(e) => put({ [key]: e.target.value })} />);
  const on = (k: string) => !isHidden(rules, k);
  const need = (k: string) => isRequired(rules, k);
  const own = (key: string, x: string) => setV((s) => ({ ...s, custom: { ...s.custom, [key]: x } }));

  const ownInput = (f: FieldDef & { required: boolean }) => {
    const label = (lang === 'bn' ? f.label_bn : f.label_en) || f.label_en;
    const help = (lang === 'bn' ? f.help_bn : f.help_en) || f.help_en || f.help_bn;
    const x = v.custom[f.key] ?? '';
    const options = (f.config.options ?? []).map((o) => ({ key: o.key, name: (lang === 'bn' ? o.label_bn : o.label_en) || o.label_en || o.key }));
    return field(`custom.${f.key}`, label, f.required, (a) => {
      switch (f.type) {
        case 'long_text': return <textarea {...a} rows={3} value={x} onChange={(e) => own(f.key, e.target.value)} />;
        case 'dropdown': case 'rating': case 'yes_no': return (
          <select {...a} value={x} onChange={(e) => own(f.key, e.target.value)}>
            <option value="">{t('Not chosen')}</option>
            {f.type === 'yes_no' ? <><option value="true">{t('Yes')}</option><option value="false">{t('No')}</option></>
              : f.type === 'rating' ? [1, 2, 3, 4, 5].map((n) => <option key={n} value={n}>{'★'.repeat(n)}</option>)
                : options.map((o) => <option key={o.key} value={o.key}>{o.name}</option>)}
          </select>
        );
        case 'multi_select': {
          const chosen = x.split(',').filter(Boolean);
          return (
            <div id={a.id} role="group" aria-label={label} tabIndex={-1} aria-describedby={a['aria-describedby']} className="ticks" data-invalid={a['aria-invalid']}>
              {options.map((o) => <label key={o.key} className="check"><input type="checkbox" checked={chosen.includes(o.key)} aria-invalid={a['aria-invalid']} onChange={(e) => own(f.key, options.map((y) => y.key).filter((k) => (k === o.key ? e.target.checked : chosen.includes(k))).join(','))} /> {o.name}</label>)}
            </div>
          );
        }
        default: return <input {...a} type={f.type === 'date' ? 'date' : f.type === 'phone' ? 'tel' : 'text'} inputMode={f.type === 'integer' ? 'numeric' : ['decimal', 'currency'].includes(f.type) ? 'decimal' : undefined} value={x} autoComplete="off" onChange={(e) => own(f.key, e.target.value)} />;
      }
    }, help);
  };

  return (
    <form ref={box} className="lead-form" noValidate aria-busy={busy} onSubmit={(e) => { e.preventDefault(); save((e.nativeEvent as SubmitEvent).submitter?.getAttribute('value') === 'next'); }}>
      {saved && <p role="status" className="saved">{t('Lead added.')} <Link href={`/app/leads/${saved.id}`}>{saved.name}</Link></p>}
      <section className="card">
        <h2>{t('Who')}</h2>
        <div className="fields">
          {text('name', t('Name'), { required: true, max: 120 })}
          {text('phone', t('Phone'), { type: 'tel', required: v.whatsapp_same, hint: '01XXXXXXXXX' })}
          {v.phone.trim() && text('phone_intro', t('Who is on this number'), { hint: t('e.g. the elder brother') })}
          <label className="check"><input type="checkbox" checked={v.whatsapp_same} onChange={(e) => put({ whatsapp_same: e.target.checked })} /> {t('WhatsApp is on this number')}</label>
          {!v.whatsapp_same && text('whatsapp_number', t('WhatsApp number'), { type: 'tel' })}
          {!v.whatsapp_same && text('whatsapp_username', t('WhatsApp username'), { hint: '@name' })}
        </div>
        {same.length > 0 && (
          <div className="same" role="status">
            <b>{t('Already here with this number')}</b>
            <ul>{same.map((s) => <li key={s.id}>{s.can_open ? <Link href={`/app/leads/${s.id}`} target="_blank">{s.name || t('No name')}</Link> : s.name || t('No name')}<span className="muted"> {[s.phone, s.stage, s.owner].filter(Boolean).join(' · ')}</span></li>)}</ul>
            {!edit && <label className="check"><input type="checkbox" checked={anyway} onChange={(e) => setAnyway(e.target.checked)} /> {t('Save this one anyway')}</label>}
          </div>
        )}
      </section>
      <section className="card">
        <h2>{t('Admission')}</h2>
        <div className="fields">
          {on('course') && has.courses && (
            <div className="field span">
              <span id="f-course" className="label">{t('Course')}{need('course') && <span className="need"> *</span>}</span>
              <div className="ticks" role="group" aria-labelledby="f-course">
                {courses.map((c) => <label key={c.id} className="check"><input type="checkbox" checked={v.courses.includes(c.id)} aria-invalid={!!bad.course} onChange={(e) => put({ courses: e.target.checked ? [...v.courses, c.id] : v.courses.filter((x) => x !== c.id) })} /> {c.name}</label>)}
              </div>
              {bad.course && <span className="error">{t(bad.course)}</span>}
            </div>
          )}
          {on('branch') && has.branches && field('branch', t('Branch'), need('branch'), (a) => (
            <select {...a} value={v.branch_id} onChange={(e) => put({ branch_id: e.target.value })}><option value="">{t('Not chosen')}</option>{branches.map((b) => <option key={b.id} value={b.id}>{b.name}</option>)}</select>
          ))}
          {on('source') && field('source', t('Source'), need('source'), (a) => (
            <select {...a} value={v.source_id} disabled={edit?.sourceFixed} onChange={(e) => put({ source_id: e.target.value })}><option value="">{t('Not chosen')}</option>{sources.map((s) => <option key={s.id} value={s.id}>{s.name}</option>)}</select>
          ))}
          {on('rating') && field('rating', t('Interest'), need('rating'), (a) => (
            <select {...a} value={v.rating} onChange={(e) => put({ rating: e.target.value })}><option value="">{t('Not chosen')}</option><option value="hot">{t('Hot')}</option><option value="warm">{t('Warm')}</option><option value="cold">{t('Cold')}</option></select>
          ))}
          {on('referred_by') && text('referred_by', t('Referred by'), { required: need('referred_by') })}
        </div>
      </section>
      {['alt_phone', 'email', 'area', 'workplace', 'guardian', 'notes'].some(on) && (
        <section className="card">
          <h2>{t('More')}</h2>
          <div className="fields">
            {on('alt_phone') && text('alt_phone', t('Another number'), { type: 'tel', required: need('alt_phone') })}
            {on('alt_phone') && v.alt_phone.trim() && text('alt_phone_intro', t('Who is on the other number'))}
            {on('email') && text('email', t('Email'), { type: 'email', required: need('email') })}
            {on('area') && text('area', t('Area'), { required: need('area') })}
            {on('workplace') && text('workplace', t('School or workplace'), { required: need('workplace') })}
            {on('guardian') && text('guardian_name', t('Guardian\'s name'), { required: need('guardian') })}
            {on('guardian') && text('guardian_relation', t('Guardian\'s relation'))}
            {on('guardian') && text('guardian_phone', t('Guardian\'s number'), { type: 'tel' })}
            {on('guardian') && v.guardian_phone.trim() && text('guardian_phone_intro', t('Who is on the guardian\'s number'))}
            {on('notes') && <div className="span">{field('notes', t('Notes'), need('notes'), (a) => <textarea {...a} rows={4} value={v.notes} onChange={(e) => put({ notes: e.target.value })} />)}</div>}
          </div>
        </section>
      )}
      {sectionsOf(ownFields(defs, rules, v), rules).map((g, i) => (
        <section className="card" key={i}>
          <h2>{(g.title && ((lang === 'bn' ? g.title.title_bn : g.title.title_en) || g.title.title_en || g.title.title_bn)) || t('Own fields')}</h2>
          <div className="fields">{g.fields.map(ownInput)}</div>
        </section>
      ))}
      <div className="form-end">
        {error && <p role="alert" className="error">{error}</p>}
        <button className="btn" disabled={busy}>{busy ? t('Saving…') : t('Save')}</button>
        {!edit && <button className="btn secondary" value="next" disabled={busy}>{t('Save and add the next')}</button>}
        <Link className="btn ghost" href={edit ? `/app/leads/${edit.id}` : '/app/leads'}>{t('Cancel')}</Link>
      </div>
    </form>
  );
}
