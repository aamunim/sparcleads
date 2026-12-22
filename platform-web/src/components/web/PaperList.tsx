'use client';

import { useState } from 'react';
import { useLang, useT } from '@/components/console/Lang';
import { Pill } from '@/components/console/ui';
import { ActForm } from './ActForm';

type SentFile = { id: string; name: string | null; path: string; status: 'waiting' | 'accepted' | 'rejected'; reason: string | null };
export type Paper = {
  id: string; name: string; name_bn: string | null; is_required: boolean; applies: boolean; status: 'received' | 'not_needed' | null; note: string | null;
  copy_type: 'original' | 'photocopy' | null; kept_at: string | null; returned_at: string | null; files?: SentFile[];
};
export type Papers = { required: number; received: number; missing: number; files_waiting: number; kept_at: string | null; can_edit: boolean; papers: Paper[] };

/** Which papers are in; ticked, described and handed back here by whoever may edit the lead (D345). */
export function PaperList({ lead, data, places, back }: { lead: string; data: Papers | null; places: string[]; back: string }) {
  const t = useT();
  if (!data?.papers.length) return null;
  const base = (what: string, paper?: string) => (
    <><input type="hidden" name="id" value={lead} /><input type="hidden" name="do" value={what} />{paper && <input type="hidden" name="paper" value={paper} />}</>
  );
  return (
    <details>
      <summary>
        {t('Papers: {0} of {1} in', data.received, data.required)}
        {data.files_waiting > 0 && <> <Pill tone="warn">{t('{0} sent, to check', data.files_waiting)}</Pill></>}
      </summary>
      <ul className="list papers">
        {data.papers.map((x) => <PaperRow key={x.id} x={x} edit={data.can_edit} back={back} base={base} />)}
      </ul>
      {data.kept_at && <p className="muted">{t('Kept at: {0}', data.kept_at)}</p>}
      {data.can_edit && (
        <details className="act">
          <summary className="btn secondary small">{data.kept_at ? t('Change the place') : t('Where are the papers kept?')}</summary>
          <ActForm back={back}>
            {base('paper_place')}
            <label>
              {t('Place')}
              <input name="kept" key={data.kept_at ?? ''} defaultValue={data.kept_at ?? ''} maxLength={120} list={`places-${lead}`} placeholder={t('e.g. Cupboard 2, shelf 3, file 42')} />
            </label>
            <datalist id={`places-${lead}`}>{places.map((p) => <option key={p} value={p} />)}</datalist>
            <button type="submit">{t('Save place')}</button>
          </ActForm>
        </details>
      )}
    </details>
  );
}

function PaperRow({ x, edit, back, base }: { x: Paper; edit: boolean; back: string; base: (what: string, paper?: string) => React.ReactNode }) {
  const t = useT();
  const lang = useLang();
  const [status, setStatus] = useState<string>(x.status ?? '');
  const original = x.status === 'received' && x.copy_type === 'original';
  const about = [
    x.status === 'received' && (x.copy_type === 'original' ? t('Original') : t('Photocopy')),
    original && (x.returned_at ? t('Handed back') : t('With us')), x.kept_at, x.note, !x.applies && t('No longer needed for this course'),
  ].filter(Boolean).join(' · ');
  return (
    <li>
      <div className="row between">
        <span className="grow">
          {(lang === 'bn' && x.name_bn) || x.name}{!x.is_required && <span className="muted"> {t('(optional)')}</span>}
          {about && <span className="muted" style={{ display: 'block' }}>{about}</span>}
        </span>
        <Pill tone={x.status === 'received' ? 'ok' : x.status === 'not_needed' || !x.is_required ? 'neutral' : 'warn'}>
          {x.status === 'received' ? t('Received') : x.status === 'not_needed' ? t('Not needed') : t('Not received')}
        </Pill>
      </div>
      {(x.files ?? []).map((f) => (
        <div key={f.id} className="sent">
          <a href={`/app/leads/paper?path=${encodeURIComponent(f.path)}`} target="_blank" rel="noreferrer">{f.name || t('Paper sent by the applicant')}</a>{' '}
          {f.status !== 'waiting' && <span className="muted">{f.status === 'accepted' ? t('Accepted') : [t('Sent back'), f.reason].filter(Boolean).join(': ')}</span>}
          {f.status === 'waiting' && edit && (
            <div className="acts">
              <ActForm back={back} keepOpen className="row">
                {base('paper_file')}<input type="hidden" name="file" value={f.id} />
                <button type="submit" name="value" value="1" className="small">{t('Accept')}</button>
              </ActForm>
              <details className="act">
                <summary className="btn secondary small">{t('Send back')}</summary>
                <ActForm back={back}>
                  {base('paper_file')}<input type="hidden" name="file" value={f.id} />
                  <label>{t('What is wrong? The applicant sees this.')}<input name="note" required maxLength={200} /></label>
                  <button type="submit" name="value" value="0">{t('Send back')}</button>
                </ActForm>
              </details>
            </div>
          )}
        </div>
      ))}
      {edit && (
        <div className="acts">
          {!x.status && (
            <ActForm back={back} keepOpen className="row">
              {base('paper', x.id)}<input type="hidden" name="copy" value="photocopy" />
              <button type="submit" name="value" value="received" className="secondary small">✓ {t('Mark received')}</button>
            </ActForm>
          )}
          {original && (
            <ActForm back={back} keepOpen className="row">
              {base('paper_back', x.id)}
              <button type="submit" name="value" value={x.returned_at ? '0' : '1'} className="secondary small">{x.returned_at ? t('Back with us') : t('Hand back')}</button>
            </ActForm>
          )}
          <details className="act">
            <summary className="btn secondary small">{t('Details')}</summary>
            <ActForm back={back} key={[x.status, x.copy_type, x.kept_at, x.note].join('|')}>
              {base('paper', x.id)}
              <label>
                {t('Status')}
                <select name="value" value={status} onChange={(e) => setStatus(e.target.value)}>
                  <option value="">{t('Not received')}</option><option value="received">{t('Received')}</option><option value="not_needed">{t('Not needed')}</option>
                </select>
              </label>
              {status === 'received' && (
                <>
                  <label>
                    {t('Original or photocopy')}
                    <select name="copy" defaultValue={x.copy_type ?? 'photocopy'}><option value="photocopy">{t('Photocopy')}</option><option value="original">{t('Original')}</option></select>
                  </label>
                  <label>{t('Kept somewhere else? (optional)')}<input name="kept" defaultValue={x.kept_at ?? ''} maxLength={120} /></label>
                </>
              )}
              {status !== '' && <label>{status === 'not_needed' ? t('Why is it not needed?') : t('Note (optional)')}<input name="note" defaultValue={x.note ?? ''} maxLength={500} /></label>}
              <button type="submit">{t('Save')}</button>
            </ActForm>
          </details>
        </div>
      )}
    </li>
  );
}
