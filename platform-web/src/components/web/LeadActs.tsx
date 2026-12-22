'use client';

import { useState } from 'react';
import { Icon } from '@/components/console/Icon';
import { useT } from '@/components/console/Lang';
import { ActForm } from './ActForm';

type Option = { id: string; name: string };
export type StageOption = Option & { noteRequired: boolean; askDate: boolean; dateLabel: string | null };
export type Reason = Option & { parent: string | null; asksWhere: boolean; noteRequired: boolean };

/** The changes of one lead, each closed until it is wanted. */
export function LeadActs({ id, back, starred, rating, closed, stages, people, reasons, canGive }: {
  id: string; back: string; starred: boolean; rating: string | null; closed: 'open' | 'lost' | 'done'; stages: StageOption[]; people: Option[]; reasons: Reason[]; canGive: boolean;
}) {
  const t = useT();
  const [stageId, setStageId] = useState('');
  const [reasonId, setReasonId] = useState('');
  const stage = stages.find((s) => s.id === stageId);
  const reason = reasons.find((r) => r.id === reasonId);
  const subs = reasons.filter((r) => r.parent === reasonId && reasonId);
  const base = (what: string) => <><input type="hidden" name="id" value={id} /><input type="hidden" name="do" value={what} /></>;
  const box = (key: string, label: string, form: React.ReactNode) => (
    <details key={key} name={`act-${id}`} className="act"><summary className="btn secondary small">{label}</summary>{form}</details>
  );
  return (
    <div className="acts">
      <ActForm back={back} className="row">
        {base('star')}
        <button type="submit" name="value" value={starred ? '0' : '1'} className="secondary small">{starred ? `★ ${t('Remove star')}` : `☆ ${t('Star')}`}</button>
      </ActForm>
      {box('note', t('Note'), (
        <ActForm back={back}>
          {base('note')}
          <label>{t('Note')}<textarea name="note" required maxLength={2000} rows={3} /></label>
          <button type="submit">{t('Save note')}</button>
        </ActForm>
      ))}
      {closed !== 'done' && box('call', t('Next call'), (
        <ActForm back={back}>
          {base('call')}
          <label>{t('Date and time')}<input type="datetime-local" name="due" required /></label>
          <label>{t('Note (optional)')}<input name="note" maxLength={500} /></label>
          <button type="submit">{t('Save next call')}</button>
        </ActForm>
      ))}
      {closed === 'open' && box('stage', t('Stage'), (
        <ActForm back={back}>
          {base('stage')}
          <label>
            {t('Move to')}
            <select name="value" required value={stageId} onChange={(e) => setStageId(e.target.value)}>
              <option value="">{t('Choose a stage.')}</option>
              {stages.map((s) => <option key={s.id} value={s.id}>{s.name}</option>)}
            </select>
          </label>
          {stage?.askDate && <label>{stage.dateLabel || t('Date and time')}<input type="datetime-local" name="due" required /></label>}
          <label>{stage?.noteRequired ? t('Note') : t('Note (optional)')}<input name="note" required={stage?.noteRequired} maxLength={500} /></label>
          <button type="submit">{t('Change stage')}</button>
        </ActForm>
      ))}
      {box('rating', t('Interest'), (
        <ActForm back={back}>
          {base('rating')}
          <label>
            {t('Interest')}
            <select name="value" defaultValue={rating ?? ''}>
              <option value="hot">{t('Hot')}</option><option value="warm">{t('Warm')}</option><option value="cold">{t('Cold')}</option><option value="">{t('Not set')}</option>
            </select>
          </label>
          <button type="submit">{t('Save')}</button>
        </ActForm>
      ))}
      {canGive && box('give', t('Give to'), (
        <ActForm back={back}>
          {base('give')}
          <label>
            {t('Person')}
            <select name="value" required defaultValue=""><option value="">{t('Choose a person.')}</option>{people.map((x) => <option key={x.id} value={x.id}>{x.name}</option>)}</select>
          </label>
          <label>{t('Note for them (optional)')}<input name="note" maxLength={500} /></label>
          <button type="submit">{t('Hand over')}</button>
        </ActForm>
      ))}
      {closed === 'open' && box('lost', t('Not now'), (
        <ActForm back={back}>
          {base('lost')}
          <label>
            {t('Why?')}
            <select name="reason" required value={reasonId} onChange={(e) => setReasonId(e.target.value)}>
              <option value="">{t('Choose a reason')}</option>
              {reasons.filter((r) => !r.parent).map((r) => <option key={r.id} value={r.id}>{r.name}</option>)}
            </select>
          </label>
          {subs.length > 0 && (
            <label>{t('More detail')}<select name="sub" defaultValue=""><option value="">{t('Not chosen')}</option>{subs.map((r) => <option key={r.id} value={r.id}>{r.name}</option>)}</select></label>
          )}
          {reason?.asksWhere && <label>{t('Where did they go?')}<input name="went" maxLength={80} /></label>}
          <label>{reason?.noteRequired ? t('Note') : t('Note (optional)')}<input name="note" required={reason?.noteRequired} maxLength={1000} /></label>
          <label>{t('Try again on (optional)')}<input type="datetime-local" name="due" /></label>
          <button type="submit">{t('Move to Not Now')}</button>
        </ActForm>
      ))}
      {closed === 'lost' && box('reopen', t('Open again'), (
        <ActForm back={back}>
          {base('reopen')}
          <label>{t('Stage')}<select name="value" defaultValue=""><option value="">{t('The usual one')}</option>{stages.map((s) => <option key={s.id} value={s.id}>{s.name}</option>)}</select></label>
          <label>{t('Note (optional)')}<input name="note" maxLength={500} /></label>
          <button type="submit">{t('Open again')}</button>
        </ActForm>
      ))}
    </div>
  );
}

/** The dark bar for ticked rows: choose what, then with what. */
export function BulkBar({ stages, tags, people }: { stages: StageOption[]; tags: Option[]; people: Option[] }) {
  const t = useT();
  const [what, setWhat] = useState('note');
  // a stage that asks a date for each lead is moved one by one
  const lists: Record<string, Option[]> = {
    stage: stages.filter((s) => !s.askDate),
    rating: [{ id: 'hot', name: t('Hot') }, { id: 'warm', name: t('Warm') }, { id: 'cold', name: t('Cold') }, { id: 'none', name: t('Not set') }],
    tag_add: tags, tag_remove: tags, give: people,
  };
  return (
    <div className="bulk" role="group" aria-label={t('For the ticked leads')}>
      <span className="picked" />
      <input type="hidden" name="bulk" value="1" />
      <select name="do" aria-label={t('What to do')} value={what} onChange={(e) => setWhat(e.target.value)}>
        <option value="note">{t('Note')}</option>
        <option value="stage">{t('Stage')}</option>
        <option value="rating">{t('Interest')}</option>
        <option value="tag_add">{t('Add a tag')}</option>
        <option value="tag_remove">{t('Remove a tag')}</option>
        <option value="give">{t('Give to')}</option>
      </select>
      {lists[what] && (
        <select key={what} name="value" required aria-label={t('Choose')} defaultValue="">
          <option value="">{t('Choose')}</option>
          {lists[what].map((x) => <option key={x.id} value={x.id}>{x.name}</option>)}
        </select>
      )}
      {['note', 'stage', 'give'].includes(what) && (
        <input
          name="note" required={what === 'note'} maxLength={what === 'note' ? 2000 : 500} aria-label={t('Note')}
          placeholder={what === 'note' ? t('The same note for each') : t('Note (optional)')} style={{ flex: '1 1 200px' }}
        />
      )}
      <button type="submit"><Icon name="arrow" size={16} /> {t('Do it')}</button>
    </div>
  );
}

/** Ticks every row of the page. */
export function TickAll() {
  const t = useT();
  return (
    <input
      type="checkbox" aria-label={t('Tick all on this page')}
      onChange={(e) => e.currentTarget.form?.querySelectorAll<HTMLInputElement>('input[name=id]').forEach((x) => { x.checked = e.currentTarget.checked; })}
    />
  );
}
