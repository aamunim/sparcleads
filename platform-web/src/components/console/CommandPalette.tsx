'use client';

import { useRouter } from 'next/navigation';
import { useEffect, useMemo, useRef, useState } from 'react';
import { statusLabel } from '@/lib/console';
import { matchNav, taka } from '@/lib/consoleUi';
import { Icon } from './Icon';
import { useT } from './Lang';

type Inst = { id: string; name: string; short_id: string; status: string };
type Inv = { id: string; number: string; institution: string; institution_id: string; status: string; total: number };
type Hit = { href: string; title: string; hint?: string; group: string };

// Ctrl+K / ⌘K: jump to any page, institution (name, short id, email, phone) or invoice number (D222).
export function CommandPalette() {
  const t = useT();
  const router = useRouter();
  const [open, setOpen] = useState(false);
  const [q, setQ] = useState('');
  const [found, setFound] = useState<{ institutions: Inst[]; invoices: Inv[] }>({ institutions: [], invoices: [] });
  const [busy, setBusy] = useState(false);
  const [active, setActive] = useState(0);
  const input = useRef<HTMLInputElement>(null);

  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === 'k') {
        e.preventDefault();
        setOpen((o) => !o);
      } else if (e.key === '/' && !open && !(e.target instanceof HTMLInputElement || e.target instanceof HTMLTextAreaElement || e.target instanceof HTMLSelectElement)) {
        e.preventDefault();
        setOpen(true);
      }
    };
    document.addEventListener('keydown', onKey);
    return () => document.removeEventListener('keydown', onKey);
  }, [open]);

  useEffect(() => {
    if (open) setTimeout(() => input.current?.focus(), 0);
    else { setQ(''); setFound({ institutions: [], invoices: [] }); setActive(0); }
  }, [open]);

  useEffect(() => {
    const term = q.trim();
    if (term.length < 2) { setFound({ institutions: [], invoices: [] }); return; }
    const ctl = new AbortController();
    const timer = setTimeout(async () => {
      setBusy(true);
      try {
        const res = await fetch(`/console/search?q=${encodeURIComponent(term)}`, { signal: ctl.signal });
        if (res.ok) setFound(await res.json());
      } catch { /* typing on */ } finally { setBusy(false); }
    }, 200);
    return () => { clearTimeout(timer); ctl.abort(); };
  }, [q]);

  const hits: Hit[] = useMemo(() => {
    const pages = matchNav(q, t).map((p) => ({ href: p.href, title: t(p.label), group: t('Pages') }));
    const inst = found.institutions.map((i) => ({ href: `/console/institutions/${i.id}`, title: i.name, hint: `${i.short_id} · ${t(statusLabel(i.status))}`, group: t('Institutions') }));
    const inv = found.invoices.map((i) => ({ href: `/console/billing?status=${i.status}#inv-${i.id}`, title: i.number, hint: `${i.institution} · ${taka(i.total)} · ${t(i.status)}`, group: t('Invoices') }));
    const more = q.trim().length >= 2 ? [{ href: `/console?q=${encodeURIComponent(q.trim())}`, title: t('Search institutions for “{0}”', q.trim()), group: t('Institutions') }] : [];
    return [...inst, ...inv, ...more, ...pages];
  }, [q, found, t]);

  useEffect(() => { setActive(0); }, [hits.length]);

  function go(h: Hit | undefined) {
    if (!h) return;
    setOpen(false);
    router.push(h.href);
  }

  return (
    <>
      <button type="button" className="cmdk-trigger" onClick={() => setOpen(true)} aria-haspopup="dialog">
        <Icon name="search" />
        <span className="cmdk-text">{t('Search institutions, phone, invoice…')}</span>
        <kbd>Ctrl K</kbd>
      </button>
      {open && (
        <div className="cmdk-scrim" onClick={(e) => { if (e.target === e.currentTarget) setOpen(false); }}>
          <div className="cmdk" role="dialog" aria-modal="true" aria-label={t('Search')}>
            <input
              ref={input}
              value={q}
              onChange={(e) => setQ(e.target.value)}
              placeholder={t('Type a name, short id, phone, email or invoice number')}
              aria-label={t('Search')}
              aria-controls="cmdk-list"
              onKeyDown={(e) => {
                if (e.key === 'Escape') setOpen(false);
                else if (e.key === 'ArrowDown') { e.preventDefault(); setActive((a) => Math.min(hits.length - 1, a + 1)); }
                else if (e.key === 'ArrowUp') { e.preventDefault(); setActive((a) => Math.max(0, a - 1)); }
                else if (e.key === 'Enter') { e.preventDefault(); go(hits[active]); }
              }}
            />
            <ul id="cmdk-list" role="listbox">
              {hits.map((h, i) => (
                <li key={`${h.group}-${h.href}-${i}`} role="option" aria-selected={i === active}>
                  {(i === 0 || hits[i - 1].group !== h.group) && <div className="group">{h.group}</div>}
                  <a href={h.href} data-active={i === active} onMouseEnter={() => setActive(i)}
                    onClick={(e) => { e.preventDefault(); go(h); }}>
                    <span>{h.title}</span>
                    {h.hint && <small>{h.hint}</small>}
                  </a>
                </li>
              ))}
              {hits.length === 0 && <li className="group">{busy ? t('Searching…') : t('Nothing found')}</li>}
            </ul>
            <div className="foot">{t('↑ ↓ to move · Enter to open · Esc to close')}{busy ? t(' · searching…') : ''}</div>
          </div>
        </div>
      )}
    </>
  );
}
