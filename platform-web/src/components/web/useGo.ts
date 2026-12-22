'use client';

import { useRouter } from 'next/navigation';
import { useEffect, useRef, useTransition } from 'react';
import type { Query } from '@/lib/webLeads';

/** Moves to the same table with a part changed. Two quick choices add up: the second one does not wait for the first page. */
export function useGo(q: Query, href: (q: Query, change: Query) => string) {
  const router = useRouter();
  const [busy, start] = useTransition();
  const want = useRef(q);
  useEffect(() => { if (!busy) want.current = q; }, [busy, q]);
  const go = (change: Query) => {
    const to = href(want.current, change);
    want.current = Object.fromEntries(new URLSearchParams(to.split('?')[1] ?? ''));
    start(() => router.push(to));
  };
  return { go, busy, refresh: () => start(() => router.refresh()) };
}
