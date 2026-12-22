import Link from 'next/link';
import { Icon } from '@/components/console/Icon';
import type { Lang, T } from '@/lib/consoleText';
import type { Lookups } from '@/lib/webLookups';
import { LeadBody, type LeadData } from './LeadDetail';

/** One lead or student beside a table. */
export function LeadPanel({ data, look, t, lang, back, close }: {
  data: LeadData | { error: string }; look: Lookups; t: T; lang: Lang; back: string; close: string;
}) {
  const bad = 'error' in data;
  return (
    <aside className="card lead-panel" aria-label={t('The chosen lead')}>
      <div className="card-head">
        <h2>{bad ? t('Lead') : data.got.lead.name || t('No name')}</h2>
        <div className="actions">
          {!bad && <Link className="btn secondary small" href={`/app/leads/${data.got.lead.id}`}>{t('Full page')}</Link>}
          <Link className="btn ghost small" href={close} scroll={false} aria-label={t('Close')}><Icon name="close" size={16} /></Link>
        </div>
      </div>
      {bad ? <p role="alert" className="error">{t(data.error)}</p> : <LeadBody data={data} look={look} t={t} lang={lang} back={back} />}
    </aside>
  );
}
