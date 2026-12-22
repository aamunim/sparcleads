import type { ReactNode } from 'react';
import { Card, Pill } from '@/components/console/ui';
import type { Lang, T } from '@/lib/consoleText';
import { taka, type Tone } from '@/lib/consoleUi';
import type { Concession, Discount, FeeInfo, FeeTalk, Said } from '@/lib/webFee';
import { ActForm } from './ActForm';

const STATE: Record<Discount['status'], { label: string; tone: Tone }> = {
  pending: { label: 'Waits for an answer', tone: 'warn' }, approved: { label: 'Approved', tone: 'ok' }, rejected: { label: 'Not approved', tone: 'neutral' },
  cancelled: { label: 'Taken back', tone: 'neutral' }, expired: { label: 'Time over', tone: 'neutral' },
};
const SAID: Record<Said['kind'], string> = { quoted: 'We said the fee', lead_asked: 'The lead asked', offer: 'We offered', note: 'Note' };

/** One course's fee talk: the numbers, what was said, and the discounts (D349). */
export function FeeTalkCard({ x, info, lead, open, concessions, t, lang, at }: {
  x: FeeTalk; info: FeeInfo; lead: string; open: boolean; concessions: Concession[]; t: T; lang: Lang; at: (iso: string) => string;
}) {
  const back = `/app/leads/${lead}/fee`;
  const course = (lang === 'bn' && x.course_bn) || x.course;
  const locked = x.status === 'locked';
  const base = (what: string, more?: ReactNode) => <><input type="hidden" name="id" value={lead} /><input type="hidden" name="do" value={what} /><input type="hidden" name="talk" value={x.id} />{more}</>;
  return (
    <Card title={course} actions={locked ? <Pill tone="ok">{t('Final')}</Pill> : <Pill>{t('Talking')}</Pill>}>
      <dl className="kv">
        {x.numbers.items.map((i, n) => <Pair key={i.id ?? n} label={i.name}>{taka(i.amount)}</Pair>)}
        <Pair label={t('Full fee')}>{taka(x.numbers.full)}</Pair>
        {x.numbers.discount > 0 && <Pair label={t('Discounts')}>−{taka(x.numbers.discount)}</Pair>}
        <Pair label={t('To pay')}><b>{taka(x.numbers.final)}</b></Pair>
        {x.paid > 0 && <Pair label={t('Paid')}>{taka(x.paid)}</Pair>}
      </dl>
      {x.list_changed && (
        <div className="same" role="status">
          <p style={{ margin: 0 }}>{t('The course\'s fee list changed after the admission.')} {t('The discount stays the same amount.')}</p>
          {info.can_change_final && <ActForm back={back} className="row">{base('fee_new_list')}<button type="submit" className="secondary small">{t('Use the new list')}</button></ActForm>}
        </div>
      )}
      {x.discounts.length > 0 && <h3>{t('Discounts')}</h3>}
      <ul className="list">
        {x.discounts.map((d) => (
          <li key={d.id}>
            <span className="grow">
              {t('{0} off {1}', taka(d.amount), d.fee_name || t('Full fee'))}
              <span className="muted" style={{ display: 'block' }}>{[d.reason, d.note, d.requested_by, d.status === 'approved' && !locked && d.expires_at && t('until {0}', at(d.expires_at)), d.decision_note].filter(Boolean).join(' · ')}</span>
            </span>
            <Pill tone={STATE[d.status].tone}>{t(STATE[d.status].label)}</Pill>
            {open && d.can_cancel && ['pending', 'approved'].includes(d.status) && (
              <details className="act">
                <summary className="btn secondary small">{t('Take back')}</summary>
                <ActForm back={back}>{base('fee_take_back', <input type="hidden" name="discount" value={d.id} />)}<button type="submit" className="danger">{t('Yes, take this discount back')}</button></ActForm>
              </details>
            )}
          </li>
        ))}
      </ul>
      {open && <DiscountForms x={x} info={info} base={base} back={back} concessions={concessions} t={t} lang={lang} />}
      {(x.events.length > 0 || open) && <h3>{t('What was said')}</h3>}
      <ul className="list">
        {x.events.map((e) => (
          <li key={e.id}>
            <span className="grow">{t(SAID[e.kind])}{e.amount !== null && <> <b>{taka(e.amount)}</b></>}{e.note && `: ${e.note}`}<span className="muted" style={{ display: 'block' }}>{[at(e.at), e.by].filter(Boolean).join(' · ')}</span></span>
          </li>
        ))}
      </ul>
      {open && (
        <details className="act">
          <summary className="btn secondary small">{t('Write what was said')}</summary>
          <ActForm back={back}>
            {base('fee_say')}
            <label>{t('Who said what')}<select name="value" defaultValue="lead_asked">{(Object.keys(SAID) as Said['kind'][]).map((k) => <option key={k} value={k}>{t(SAID[k])}</option>)}</select></label>
            <label>{t('Amount (৳), not for a note')}<input name="amount" inputMode="decimal" autoComplete="off" maxLength={14} /></label>
            <label>{t('Note (optional)')}<input name="note" maxLength={500} /></label>
            <button type="submit">{t('Save')}</button>
          </ActForm>
        </details>
      )}
    </Card>
  );
}

const Pair = ({ label, children }: { label: string; children: ReactNode }) => <><dt>{label}</dt><dd>{children}</dd></>;

function DiscountForms({ x, info, base, back, concessions, t, lang }: { x: FeeTalk; info: FeeInfo; base: (what: string, more?: ReactNode) => ReactNode; back: string; concessions: Concession[]; t: T; lang: Lang }) {
  const limit = Number(info.limit);
  return (
    <div className="acts">
      <details className="act">
        <summary className="btn secondary small">{t('Give a discount')}</summary>
        <ActForm back={back}>
          {base('fee_off')}
          <p className="muted" style={{ margin: 0 }}>{limit >= 100 ? t('You can approve any discount yourself.') : limit > 0 ? t('You can give up to {0}% of the course fee yourself. More goes to somebody for approval.', limit) : t('Every discount goes to somebody for approval.')}</p>
          <label>{t('On what')}<select name="fee"><option value="">{t('Full fee')} · {taka(x.numbers.full)}</option>{x.numbers.items.filter((i) => i.id).map((i) => <option key={i.id} value={i.id!}>{i.name} · {taka(i.amount)}</option>)}</select></label>
          <label>{t('How much')}<input name="amount" required inputMode="decimal" autoComplete="off" maxLength={14} /></label>
          <label>{t('In')}<select name="unit"><option value="amount">{t('taka')}</option><option value="percent">{t('percent')}</option></select></label>
          <label>{t('Why')}
            {info.reasons.length ? <select name="reason" required={info.reason_required} defaultValue=""><option value="">{t('Not chosen')}</option>{info.reasons.map((r) => <option key={r}>{r}</option>)}</select>
              : <input name="reason" required={info.reason_required} maxLength={60} />}
          </label>
          <label>{t('Note (optional)')}<input name="note" maxLength={500} /></label>
          <button type="submit">{t('Give a discount')}</button>
        </ActForm>
      </details>
      {concessions.length > 0 && (
        <details className="act">
          <summary className="btn secondary small">{t('Ready discounts')}</summary>
          <ul className="list">
            {concessions.map((c) => (
              <li key={c.id}>
                <span className="grow">
                  {(lang === 'bn' && c.label_bn) || c.label_en}{c.amount !== null && !c.problem && <> <b>{taka(c.amount)}</b></>}{c.suggested && <> <Pill tone="info">{t('Suggested')}</Pill></>}
                  {(c.problem || c.eligibility_note) && <span className="muted" style={{ display: 'block' }}>{c.problem ? t(c.problem) : c.eligibility_note}</span>}
                </span>
                {!c.problem && <ActForm back={back} className="row">{base('fee_concession')}<button type="submit" name="value" value={c.id} className="secondary small">{t('Give a discount')}</button></ActForm>}
              </li>
            ))}
          </ul>
        </details>
      )}
    </div>
  );
}
