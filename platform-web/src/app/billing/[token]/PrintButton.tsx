"use client";

// Print or save as PDF with the browser (§8.5.5): the page has a print style without the forms.
export function PrintButton() {
  return (
    <button type="button" className="no-print" onClick={() => window.print()}>
      Print or save as PDF · প্রিন্ট বা PDF
    </button>
  );
}
