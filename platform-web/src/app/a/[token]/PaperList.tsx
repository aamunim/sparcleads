'use client';

import { useRouter } from 'next/navigation';
import { useState } from 'react';
import { usePageLang, useSay } from '@/components/PageLang';
import { fileError, fitWithin, MAX_FILE, paperState, type SelfPaper } from '@/lib/selfService';
import { nameIn } from '@/lib/pageLang';
import { removeFile } from './actions';

/** Phone pictures are made smaller here, so that they go up on a slow line. A PDF goes as it is. */
async function shrink(file: File): Promise<File> {
  if (!file.type.startsWith('image/')) return file;
  try {
    const pic = await createImageBitmap(file);
    const [w, h] = fitWithin(pic.width, pic.height);
    if (w === pic.width && file.size < 600_000) return file;
    const canvas = document.createElement('canvas');
    canvas.width = w;
    canvas.height = h;
    const g = canvas.getContext('2d');
    if (!g) return file;
    g.fillStyle = '#fff';
    g.fillRect(0, 0, w, h);
    g.drawImage(pic, 0, 0, w, h);
    const blob = await new Promise<Blob | null>((done) => canvas.toBlob(done, 'image/jpeg', 0.85));
    return blob ? new File([blob], file.name.replace(/\.\w+$/, '') + '.jpg', { type: 'image/jpeg' }) : file;
  } catch {
    return file;
  }
}

const button: React.CSSProperties = {
  display: 'inline-block',
  padding: '10px 14px',
  border: '1px solid #1f6f4a',
  borderRadius: 8,
  color: '#1f6f4a',
  cursor: 'pointer',
  fontSize: 16,
};

// The papers checklist: what is in, what waits for a check, what came back and why, and sending one.
export default function PaperList({ token, papers }: { token: string; papers: SelfPaper[] }) {
  const w = useSay();
  const lang = usePageLang();
  const router = useRouter();
  const [busy, setBusy] = useState<string | null>(null);
  const [error, setError] = useState<{ key: string; text: string } | null>(null);

  async function send(paper: string, picked: File) {
    setBusy(paper);
    setError(null);
    const file = await shrink(picked);
    let problem: string | undefined;
    if (file.size > MAX_FILE) problem = 'size';
    else {
      try {
        const body = new FormData();
        body.set('paper', paper);
        body.set('file', file, file.name);
        const res = await fetch(`/a/${token}/upload`, { method: 'POST', body });
        const out = (await res.json()) as { ok: boolean; error?: string };
        if (!out.ok) problem = out.error ?? 'network';
      } catch {
        problem = 'network';
      }
    }
    setBusy(null);
    if (problem) setError({ key: paper, text: fileError(problem, lang) });
    router.refresh();
  }

  async function takeBack(paper: string, file: string) {
    setBusy(paper);
    setError(null);
    const out = await removeFile(token, file);
    setBusy(null);
    if (!out.ok) setError({ key: paper, text: fileError(out.error, lang) });
    router.refresh();
  }

  return (
    <ul style={{ listStyle: 'none', padding: 0, display: 'grid', gap: 12 }}>
      {papers.map((p) => (
        <li key={p.key ?? p.name} style={{ border: '1px solid #d0d5dd', borderRadius: 10, padding: 12 }}>
          <strong>{nameIn(lang, p)}</strong>
          <div style={{ color: p.state === 'rejected' ? '#b42318' : undefined }}>{paperState(p.state, lang)}</div>
          {p.reason && <div>{w('কারণ', 'Why')}: {p.reason}</div>}
          {p.about && <div style={{ opacity: 0.75, fontSize: 14 }}>{p.about}</div>}
          {p.files?.map((f) => (
            <div key={f.key} style={{ display: 'flex', justifyContent: 'space-between', gap: 8, alignItems: 'center' }}>
              <span style={{ overflowWrap: 'anywhere' }}>📎 {f.name}</span>
              <button type="button" disabled={busy !== null} onClick={() => takeBack(p.key ?? '', f.key)}>
                {w('সরান', 'Remove')}
              </button>
            </div>
          ))}
          {p.key && (p.files?.length ?? 0) < 3 && (
            <label style={{ ...button, marginTop: 8, opacity: busy ? 0.6 : 1 }}>
              {busy === p.key ? w('পাঠানো হচ্ছে…', 'Sending…') : p.files?.length ? w('আরেকটি পাতা দিন', 'Add another page') : w('ছবি বা PDF দিন', 'Add a photo or PDF')}
              <input
                type="file"
                accept="image/jpeg,image/png,image/webp,application/pdf"
                disabled={busy !== null}
                style={{ position: 'absolute', width: 1, height: 1, opacity: 0 }}
                onChange={(e) => {
                  const f = e.target.files?.[0];
                  e.target.value = '';
                  if (f) void send(p.key!, f);
                }}
              />
            </label>
          )}
          {error && error.key === p.key && (
            <p role="alert" style={{ color: '#b42318', margin: '8px 0 0' }}>
              {error.text}
            </p>
          )}
        </li>
      ))}
    </ul>
  );
}
