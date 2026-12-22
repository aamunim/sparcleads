"use client";

import { useSay } from '@/components/PageLang';

export default function PrintButton() {
  const w = useSay();
  return (
    <button type="button" className="no-print" onClick={() => window.print()}>
      {w('প্রিন্ট করুন বা PDF হিসেবে রাখুন', 'Print or save as PDF')}
    </button>
  );
}
