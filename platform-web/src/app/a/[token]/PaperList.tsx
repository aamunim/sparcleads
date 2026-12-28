'use client';

import { useRouter } from 'next/navigation';
import { useState } from 'react';
import { usePageLang, useSay } from '@/components/PageLang';
import {
  acceptFor,
  fileError,
  MAX_FILE,
  paperState,
  placePicture,
  QUALITY_STEPS,
  ruleProblem,
  ruleText,
  type PaperRule,
  type SelfPaper,
} from '@/lib/selfService';
import { nameIn } from '@/lib/pageLang';
import { removeFile } from './actions';

/** Phone pictures are made smaller here, to the paper's own size and KB when it has them. A PDF goes as it is. */
async function shrink(file: File, rule?: PaperRule | null): Promise<File> {
  if (!file.type.startsWith('image/')) return file;
  try {
    const pic = await createImageBitmap(file);
    const limit = rule?.img_kb ? rule.img_kb * 1024 : null;
    let at = placePicture(pic.width, pic.height, rule);
    const same = at.width === pic.width && at.height === pic.height;
    if (same && file.size < Math.min(limit ?? 600_000, 600_000)) return file;
    let best: Blob | null = null;
    // a picture without a fixed size may also get smaller when the quality alone is not enough
    for (let round = 0; round < (rule?.width ? 1 : 4); round++) {
      const canvas = document.createElement('canvas');
      canvas.width = at.width;
      canvas.height = at.height;
      const g = canvas.getContext('2d');
      if (!g) return file;
      g.fillStyle = '#fff';
      g.fillRect(0, 0, at.width, at.height);
      g.drawImage(pic, at.x, at.y, at.w, at.h);
      for (const q of limit ? QUALITY_STEPS : [0.85]) {
        best = (await new Promise<Blob | null>((done) => canvas.toBlob(done, 'image/jpeg', q))) ?? best;
        if (!limit || (best && best.size <= limit)) break;
      }
      if (!limit || (best && best.size <= limit)) break;
      const [w, h] = [Math.round(at.w * 0.8), Math.round(at.h * 0.8)];
      at = { width: w, height: h, x: 0, y: 0, w, h };
    }
    return best ? new File([best], file.name.replace(/\.\w+$/, '') + '.jpg', { type: 'image/jpeg' }) : file;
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

  async function send(paper: string, picked: File, rule?: PaperRule | null) {
    setBusy(paper);
    setError(null);
    let problem = ruleProblem(picked.type, picked.size, rule);
    const file = problem ? picked : await shrink(picked, rule);
    if (!problem && file.size > MAX_FILE) problem = 'size';
    if (!problem) {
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
    // without internet a refresh would lose the page and the message
    if (problem !== 'network') router.refresh();
  }

  const addText = (rule?: PaperRule | null) =>
    rule?.accept === 'image'
      ? w('ছবি দিন', 'Add a photo')
      : rule?.accept === 'pdf'
        ? w('PDF দিন', 'Add a PDF')
        : w('ছবি বা PDF দিন', 'Add a photo or PDF');

  async function takeBack(paper: string, file: string) {
    setBusy(paper);
    setError(null);
    const out = await removeFile(token, file).catch(() => ({ ok: false, error: 'network' }));
    setBusy(null);
    if (!out.ok) setError({ key: paper, text: fileError(out.error, lang) });
    if (out.error !== 'network') router.refresh();
  }

  return (
    <ul style={{ listStyle: 'none', padding: 0, display: 'grid', gap: 12 }}>
      {papers.map((p) => (
        <li key={p.key ?? p.name} style={{ border: '1px solid #d0d5dd', borderRadius: 10, padding: 12 }}>
          <strong>{nameIn(lang, p)}</strong>
          <div style={{ color: p.state === 'rejected' ? '#b42318' : undefined }}>{paperState(p.state, lang)}</div>
          {p.reason && <div>{w('কারণ', 'Why')}: {p.reason}</div>}
          {p.about && <div style={{ opacity: 0.75, fontSize: 14 }}>{p.about}</div>}
          {p.key && ruleText(p.rule, lang) && <div style={{ opacity: 0.75, fontSize: 14 }}>{ruleText(p.rule, lang)}</div>}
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
              {busy === p.key ? w('পাঠানো হচ্ছে…', 'Sending…') : p.files?.length ? w('আরেকটি পাতা দিন', 'Add another page') : addText(p.rule)}
              <input
                type="file"
                accept={acceptFor(p.rule)}
                disabled={busy !== null}
                style={{ position: 'absolute', width: 1, height: 1, opacity: 0 }}
                onChange={(e) => {
                  const f = e.target.files?.[0];
                  e.target.value = '';
                  if (f) void send(p.key!, f, p.rule);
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
