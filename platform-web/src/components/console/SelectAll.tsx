'use client';

// Ticks or clears every row checkbox (name="id") in the same form.
export function SelectAll({ label = 'Select all' }: { label?: string }) {
  return (
    <input
      type="checkbox"
      aria-label={label}
      onChange={(e) => {
        e.currentTarget.form?.querySelectorAll<HTMLInputElement>('input[name="id"]').forEach((c) => { c.checked = e.currentTarget.checked; });
      }}
    />
  );
}
