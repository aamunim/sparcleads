'use client';

import type { FormEvent, ReactNode } from 'react';
import { useLang, useT } from '@/components/console/Lang';
import type { FieldDef } from '@/lib/webForm';

export type Control = { id: string; 'aria-invalid': boolean; 'aria-describedby'?: string };

/** A label, its input, and what is wrong or a hint below it. */
export function Field({ name, label, required, bad, help, children }: {
  name: string; label: string; required: boolean; bad?: string; help?: string | null; children: (a: Control) => ReactNode;
}) {
  const t = useT();
  const id = `f-${name}`;
  return (
    <div className="field">
      <label htmlFor={id}>{label}{required && <span className="need" title={t('Needed')}> *</span>}</label>
      {children({ id, 'aria-invalid': !!bad, 'aria-describedby': bad || help ? `${id}-note` : undefined })}
      {(bad || help) && <span id={`${id}-note`} className={bad ? 'error' : 'muted'}>{bad ? t(bad) : help}</span>}
    </div>
  );
}

/** A field that was marked wrong is unmarked as soon as it changes; the next save looks again. Goes on the form. */
export const unmark = (set: (f: (bad: Record<string, string>) => Record<string, string>) => void) => (e: FormEvent<HTMLFormElement>) => {
  const name = (e.target as Element).closest('.field')?.querySelector('[id^="f-"]')?.id.slice(2);
  if (name) set((bad) => (name in bad ? Object.fromEntries(Object.entries(bad).filter(([k]) => k !== name)) : bad));
};

/** One of the institution's own fields; several choices are kept joined with a comma. */
export function OwnInput({ f, value: x, bad, onChange }: { f: FieldDef & { required: boolean }; value: string; bad?: string; onChange: (x: string) => void }) {
  const t = useT();
  const lang = useLang();
  const label = (lang === 'bn' ? f.label_bn : f.label_en) || f.label_en;
  const options = (f.config.options ?? []).map((o) => ({ key: o.key, name: (lang === 'bn' ? o.label_bn : o.label_en) || o.label_en || o.key }));
  const control = (a: Control) => {
    switch (f.type) {
      case 'long_text': return <textarea {...a} rows={3} value={x} onChange={(e) => onChange(e.target.value)} />;
      case 'dropdown': case 'rating': case 'yes_no': return (
        <select {...a} value={x} onChange={(e) => onChange(e.target.value)}>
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
            {options.map((o) => <label key={o.key} className="check"><input type="checkbox" checked={chosen.includes(o.key)} aria-invalid={a['aria-invalid']} onChange={(e) => onChange(options.map((y) => y.key).filter((k) => (k === o.key ? e.target.checked : chosen.includes(k))).join(','))} /> {o.name}</label>)}
          </div>
        );
      }
      default: return <input {...a} type={f.type === 'date' ? 'date' : f.type === 'phone' ? 'tel' : 'text'} inputMode={f.type === 'integer' ? 'numeric' : ['decimal', 'currency'].includes(f.type) ? 'decimal' : undefined} value={x} autoComplete="off" onChange={(e) => onChange(e.target.value)} />;
    }
  };
  return <Field name={`custom.${f.key}`} label={label} required={f.required} bad={bad} help={(lang === 'bn' ? f.help_bn : f.help_en) || f.help_en || f.help_bn}>{control}</Field>;
}
