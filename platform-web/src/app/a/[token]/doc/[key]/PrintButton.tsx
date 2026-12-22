"use client";

export default function PrintButton() {
  return (
    <button type="button" className="no-print" onClick={() => window.print()}>
      প্রিন্ট করুন বা PDF হিসেবে রাখুন
    </button>
  );
}
