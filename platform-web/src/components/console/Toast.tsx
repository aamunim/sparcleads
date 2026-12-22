'use client';

import { usePathname, useRouter, useSearchParams } from 'next/navigation';
import { useEffect, useState } from 'react';
import { useT } from './Lang';

// Shows ?msg= (and ?pack=) from a server action as a toast, then drops it from the address (D222).
export function Toast() {
  const t = useT();
  const params = useSearchParams();
  const router = useRouter();
  const path = usePathname();
  const msg = params.get('msg') ?? params.get('pack');
  const [shown, setShown] = useState<string | null>(null);
  useEffect(() => {
    if (!msg) return;
    setShown(msg);
    const next = new URLSearchParams(params.toString());
    next.delete('msg');
    next.delete('pack');
    const q = next.toString();
    router.replace(q ? `${path}?${q}` : path, { scroll: false });
    const t = setTimeout(() => setShown(null), 6000);
    return () => clearTimeout(t);
  }, [msg, params, path, router]);
  if (!shown) return null;
  return (
    <div className="toast" role="status">
      <span>{shown}</span>
      <button type="button" aria-label={t('Close')} onClick={() => setShown(null)}>✕</button>
    </div>
  );
}
