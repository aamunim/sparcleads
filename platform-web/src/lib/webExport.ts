import { listParams, type Query, type View } from './webLeads';

// The leads of the page as a CSV file (D347): the app's columns, so the file imports back as it is.

/** In the order of `export_leads`; a test holds them against the app's. */
export const EXPORT_HEADER = [
  'Name', 'Phone', 'WhatsApp number', 'WhatsApp username', 'Alt phone', 'Email', 'Area', 'Guardian name', 'Guardian phone', 'Guardian relation', 'Course', 'Stage',
  'Rating', 'Source', 'Campaign', 'Referred by', 'Lead type', 'Tags', 'Assigned to', 'Created', 'Created by', 'Next follow-up', 'Last contacted', 'Campus visit', 'Score', 'Notes',
];
export const EXPORT_MAX = 20_000;
export const EXPORT_PAGE = 1000;

function cell(v: unknown): string {
  const s = v == null ? '' : String(v);
  // a leading = + - @ would run as a formula in Excel; a plain number such as +8801… would not
  const safe = /^[=+\-@\t]/.test(s) && !/^[+-]?\d+$/.test(s) ? `'${s}` : s;
  return /[,"\r\n]/.test(safe) || safe.startsWith('0') ? `"${safe.replace(/"/g, '""')}"` : safe;
}

/** `start`: with the mark that makes Excel read Bangla. */
export const toCsv = (rows: unknown[][], start = true): string => `${start ? '\uFEFF' : ''}${rows.map((r) => `${r.map(cell).join(',')}\r\n`).join('')}`;

/** The filters of `export_leads` for what the page shows: all of its pages. */
export function exportFilters(q: Query, me: string, view: View | null): { list: Record<string, unknown> } {
  const list = listParams(q, me, view);
  for (const k of ['limit', 'offset', 'sort']) delete list[k];
  return { list };
}
