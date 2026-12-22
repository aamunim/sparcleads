'use client';

import { useEffect, useRef } from 'react';

/** Presses itself once the page is there; without JavaScript it is an ordinary button. */
export function AutoSubmit({ label }: { label: string }) {
  const button = useRef<HTMLButtonElement>(null);
  const done = useRef(false);
  useEffect(() => {
    if (done.current) return;
    done.current = true;
    button.current?.form?.requestSubmit();
  }, []);
  return <button ref={button} type="submit" className="secondary">{label}</button>;
}
