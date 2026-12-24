'use client';

import { useRef, useState } from 'react';
import { useLang, useT } from '@/components/console/Lang';
import { when } from '@/lib/webLeads';
import { VOICE_FROM, clock, lineAt, type Voice } from '@/lib/webMedia';

/** The lead's voice notes with their text; a line plays from its place (D374). */
export function VoiceList({ notes, timeZone }: { notes: Voice[]; timeZone: string }) {
  const t = useT();
  if (!notes.length) return null;
  return (
    <details>
      <summary>{t('Voice notes ({0})', notes.length)}</summary>
      <ul className="list papers">{notes.map((n) => <VoiceRow key={n.id} n={n} timeZone={timeZone} />)}</ul>
    </details>
  );
}

function VoiceRow({ n, timeZone }: { n: Voice; timeZone: string }) {
  const t = useT();
  const lang = useLang();
  const audio = useRef<HTMLAudioElement>(null);
  const [now, setNow] = useState(-1);
  const [bad, setBad] = useState(false);
  const from = (sec: number) => {
    if (!audio.current) return;
    audio.current.currentTime = sec;
    audio.current.play().catch(() => setBad(true));
  };
  return (
    <li>
      <span>
        {[t(VOICE_FROM[n.context] ?? 'Voice note'), clock(n.duration_sec)].join(' · ')}
        <span className="muted" style={{ display: 'block' }}>{[when(n.at, lang, timeZone), n.by].filter(Boolean).join(' · ')}</span>
      </span>
      <audio
        ref={audio} controls preload="none" src={`/app/leads/voice?path=${encodeURIComponent(n.path)}`} aria-label={t('Voice note')}
        onTimeUpdate={(e) => setNow(lineAt(n.segments, e.currentTarget.currentTime))} onPlaying={() => setBad(false)} onEnded={() => setNow(-1)} onError={() => setBad(true)}
      />
      {bad && <span className="muted" role="alert">{t('This voice note cannot be played.')}</span>}
      {n.segments.length > 0 && (
        <div className="said">
          {n.segments.map((x, i) => (
            <button key={i} type="button" className={i === now ? 'now' : undefined} aria-current={i === now || undefined} onClick={() => from(x.s)}>
              <span className="muted">{clock(x.s)}</span> {x.t}
            </button>
          ))}
        </div>
      )}
      {n.transcript === 'pending' && <span className="muted">{t('Writing the text…')}</span>}
    </li>
  );
}
