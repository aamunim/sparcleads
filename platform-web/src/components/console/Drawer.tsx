'use client';

import { useEffect, useId, useRef, useState, type ReactNode } from 'react';
import { Icon } from './Icon';
import { useT } from './Lang';

// A side panel for a form: opens from a button, closes with ✕, the backdrop or Escape (D222).
export function Drawer({ label, title, children, variant = 'secondary', open: startOpen = false }: {
  label: ReactNode; title: string; children: ReactNode; variant?: 'primary' | 'secondary' | 'ghost' | 'danger-outline'; open?: boolean;
}) {
  const t = useT();
  const [open, setOpen] = useState(startOpen);
  const id = useId();
  const panel = useRef<HTMLDivElement>(null);
  useEffect(() => {
    if (!open) return;
    const onKey = (e: KeyboardEvent) => { if (e.key === 'Escape') setOpen(false); };
    document.addEventListener('keydown', onKey);
    panel.current?.querySelector<HTMLElement>('input:not([type=hidden]), select, textarea, button')?.focus();
    return () => document.removeEventListener('keydown', onKey);
  }, [open]);
  return (
    <>
      <button type="button" className={variant === 'primary' ? undefined : variant} aria-haspopup="dialog" aria-expanded={open} onClick={() => setOpen(true)}>
        {label}
      </button>
      {open && (
        <>
          <div className="drawer-scrim" onClick={() => setOpen(false)} />
          <div className="drawer" role="dialog" aria-modal="true" aria-labelledby={id} ref={panel}>
            <header>
              <h2 id={id}>{title}</h2>
              <button type="button" className="ghost icon" aria-label={t('Close')} onClick={() => setOpen(false)}><Icon name="close" /></button>
            </header>
            <div className="drawer-body">{children}</div>
          </div>
        </>
      )}
    </>
  );
}
