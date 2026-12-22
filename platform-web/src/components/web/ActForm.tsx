'use client';

import { useRouter } from 'next/navigation';
import { useState, useTransition, type FormHTMLAttributes, type ReactNode } from 'react';
import { changeLeads } from '@/app/app/(in)/leads/actions';
import { useT } from '@/components/console/Lang';
import { safeBack } from '@/lib/webActs';

/** A form that changes leads: an error stays by the form with what was typed, a success closes it and shows a short message. */
export function ActForm({ back, children, className = 'stack', errorFirst, keepOpen, ...rest }: {
  back: string; children: ReactNode; className?: string; errorFirst?: boolean; keepOpen?: boolean;
} & Omit<FormHTMLAttributes<HTMLFormElement>, 'action' | 'onSubmit'>) {
  const t = useT();
  const router = useRouter();
  const [error, setError] = useState<string | null>(null);
  const [busy, start] = useTransition();
  const note = error && <p role="alert" className="error">{error}</p>;
  return (
    <form
      {...rest} className={className} aria-busy={busy}
      onSubmit={(e) => {
        e.preventDefault();
        if (busy) return;
        const form = e.currentTarget;
        const data = new FormData(form, (e.nativeEvent as SubmitEvent).submitter);
        setError(null);
        start(async () => {
          let r: Awaited<ReturnType<typeof changeLeads>>;
          try { r = await changeLeads(data); } catch { r = { error: t('That did not reach the server. Check the internet and try again.') }; }
          if ('error' in r) { setError(r.error); return; }
          form.reset();
          if (!keepOpen) form.closest('details')?.removeAttribute('open');
          const to = safeBack(back);
          router.replace(`${to}${to.includes('?') ? '&' : '?'}msg=${encodeURIComponent(r.done)}`, { scroll: false });
        });
      }}
    >
      {errorFirst && note}
      {children}
      {!errorFirst && note}
    </form>
  );
}
