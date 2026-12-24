import { Pill } from '@/components/console/ui';
import type { Lang, T } from '@/lib/consoleText';
import { when } from '@/lib/webLeads';
import { FILE_STATE, sizeText, type LeadFiles } from '@/lib/webMedia';

/** The lead's files from the institution's Google Drive (D374). They are added in the app. */
export function FileList({ data, timeZone, t, lang }: { data: LeadFiles | null; timeZone: string; t: T; lang: Lang }) {
  const files = data?.files ?? [];
  if (!data?.on || !files.length) return null;
  return (
    <details>
      <summary>{t('Files ({0})', files.length)}</summary>
      {data.drive === 'broken' && <p className="muted">{t('Google Drive was disconnected. An admin must connect it again.')}</p>}
      <ul className="list papers">
        {files.map((f) => {
          const paper = (lang === 'bn' && f.paper_bn) || f.paper;
          return (
            <li key={f.id}>
              <div className="row between">
                <span className="grow" style={{ overflowWrap: 'anywhere' }}>
                  {f.state === 'elsewhere' ? paper || f.name : <a href={`/app/leads/file?id=${f.id}`} target="_blank" rel="noreferrer">{paper || f.name}</a>}
                  <span className="muted" style={{ display: 'block' }}>{[paper && f.name, sizeText(f.size_bytes), when(f.at, lang, timeZone), f.by].filter(Boolean).join(' · ')}</span>
                </span>
                {FILE_STATE[f.state] && <Pill tone={f.state === 'failed' ? 'warn' : 'neutral'}>{t(FILE_STATE[f.state])}</Pill>}
              </div>
            </li>
          );
        })}
      </ul>
    </details>
  );
}
