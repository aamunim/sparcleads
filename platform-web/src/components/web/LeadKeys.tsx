'use client';

import { useRouter } from 'next/navigation';
import { useEffect } from 'react';

const typing = (e: KeyboardEvent) => e.target instanceof HTMLElement && e.target.matches('input:not([type=checkbox]), textarea, select, [contenteditable]');

/** The table by keyboard (§9.1): J or ↓ next lead, K or ↑ the one before, X ticks it, Enter its own page, Esc closes the panel, / searches. */
export function LeadKeys({ rows, open, close }: { rows: { id: string; panel: string; page: string }[]; open: string | null; close: string }) {
  const router = useRouter();
  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if (e.ctrlKey || e.metaKey || e.altKey || typing(e)) return;
      const at = rows.findIndex((r) => r.id === open);
      const go = (href: string | undefined) => { if (href) { e.preventDefault(); router.push(href, { scroll: false }); } };
      if (e.key === 'j' || e.key === 'ArrowDown') go(rows[Math.min(rows.length - 1, at + 1)]?.panel);
      else if (e.key === 'k' || e.key === 'ArrowUp') go(rows[Math.max(0, at - 1)]?.panel);
      else if (e.key === 'Enter' && at >= 0 && !(e.target instanceof HTMLElement && e.target.closest('a, button, summary'))) go(rows[at].page);
      else if (e.key === 'x' && at >= 0) document.querySelector<HTMLInputElement>('tr[data-open=true] input[name=id]')?.click();
      else if (e.key === 'Escape' && open) go(close);
      else if (e.key === '/') {
        e.preventDefault();
        document.querySelector<HTMLInputElement>('input[name=q]')?.focus();
      }
    };
    document.addEventListener('keydown', onKey);
    return () => document.removeEventListener('keydown', onKey);
  }, [rows, open, close, router]);
  useEffect(() => { document.querySelector('tr[data-open=true]')?.scrollIntoView({ block: 'nearest' }); }, [open]);
  return null;
}
