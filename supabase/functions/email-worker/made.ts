// The files that are made here and not read from storage (D330): a scheduled report's table as Excel or PDF.

import { Buffer } from 'node:buffer';
import { strToU8, zipSync } from 'npm:fflate@0.8.2';

export type Cell = string | number | null;
export type Table = { title: string; sub: string; head: string[]; rows: Cell[][]; total: Cell[] };

const XML = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n';
const OFFICE = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships';
const RELS = 'http://schemas.openxmlformats.org/package/2006/relationships';
const MAIN = 'http://schemas.openxmlformats.org/spreadsheetml/2006/main';
const CT = 'application/vnd.openxmlformats-officedocument.spreadsheetml.';

const esc = (s: string) =>
  // deno-lint-ignore no-control-regex
  s.replace(/[\x00-\x08\x0b\x0c\x0e-\x1f\ufffe\uffff]/g, '').replace(/&/g, '&amp;')
    .replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;');

/** 0 → A, 26 → AA. */
export function column(i: number): string {
  let out = '';
  for (let n = i + 1; n > 0; n = Math.floor((n - 1) / 26)) {
    out = String.fromCharCode(65 + (n - 1) % 26) + out;
  }
  return out;
}

/** One sheet: the heading in bold and frozen, numbers as numbers, text as text (never a formula), the total in bold. */
export function xlsx(t: Table): Uint8Array {
  const rows = [t.head, ...t.rows, t.total];
  const bold = new Set([0, rows.length - 1]);
  const sheet = rows.map((row, r) =>
    `<row r="${r + 1}">` + row.map((v, c) => {
      if (v === null || v === '') return '';
      const at = `r="${column(c)}${r + 1}"${bold.has(r) ? ' s="1"' : ''}`;
      return typeof v === 'number'
        ? `<c ${at}><v>${v}</v></c>`
        : `<c ${at} t="inlineStr"><is><t xml:space="preserve">${esc(v)}</t></is></c>`;
    }).join('') + '</row>'
  ).join('');
  const widths = t.head.map((h, c) => {
    const longest = Math.max(h.length, ...rows.map((r) => String(r[c] ?? '').length));
    return `<col min="${c + 1}" max="${c + 1}" width="${
      Math.min(Math.max(longest + 2, 10), 50)
    }" customWidth="1"/>`;
  }).join('');
  // deno-lint-ignore no-control-regex
  const name = t.title.replace(/[[\]:*?/\\\x00-\x1f]/g, ' ').replace(/^[' ]+|[' ]+$/g, '')
    .slice(0, 31).trim() || 'Report';
  const files: Record<string, string> = {
    '[Content_Types].xml':
      `<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">` +
      `<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>` +
      `<Default Extension="xml" ContentType="application/xml"/>` +
      `<Override PartName="/xl/workbook.xml" ContentType="${CT}sheet.main+xml"/>` +
      `<Override PartName="/xl/styles.xml" ContentType="${CT}styles+xml"/>` +
      `<Override PartName="/xl/worksheets/sheet1.xml" ContentType="${CT}worksheet+xml"/></Types>`,
    '_rels/.rels': `<Relationships xmlns="${RELS}"><Relationship Id="rId1" ` +
      `Type="${OFFICE}/officeDocument" Target="xl/workbook.xml"/></Relationships>`,
    'xl/workbook.xml': `<workbook xmlns="${MAIN}" xmlns:r="${OFFICE}"><sheets>` +
      `<sheet name="${esc(name)}" sheetId="1" r:id="rId1"/></sheets></workbook>`,
    'xl/_rels/workbook.xml.rels': `<Relationships xmlns="${RELS}"><Relationship Id="rId1" ` +
      `Type="${OFFICE}/worksheet" Target="worksheets/sheet1.xml"/><Relationship Id="rId2" ` +
      `Type="${OFFICE}/styles" Target="styles.xml"/></Relationships>`,
    'xl/styles.xml':
      `<styleSheet xmlns="${MAIN}"><fonts count="2"><font><sz val="11"/><name val="Calibri"/></font>` +
      `<font><b/><sz val="11"/><name val="Calibri"/></font></fonts><fills count="2"><fill><patternFill patternType="none"/></fill>` +
      `<fill><patternFill patternType="gray125"/></fill></fills><borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders>` +
      `<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs><cellXfs count="2">` +
      `<xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>` +
      `<xf numFmtId="0" fontId="1" fillId="0" borderId="0" xfId="0" applyFont="1"/></cellXfs></styleSheet>`,
    'xl/worksheets/sheet1.xml':
      `<worksheet xmlns="${MAIN}"><sheetViews><sheetView workbookViewId="0">` +
      `<pane ySplit="1" topLeftCell="A2" activePane="bottomLeft" state="frozen"/></sheetView></sheetViews>` +
      `<cols>${widths}</cols><sheetData>${sheet}</sheetData></worksheet>`,
  };
  return zipSync(
    Object.fromEntries(Object.entries(files).map(([k, v]) => [k, strToU8(XML + v)])),
  );
}

const show = (v: Cell) =>
  v === null
    ? '—'
    : typeof v === 'number'
    ? v.toLocaleString('en-IN', { maximumFractionDigits: 2 })
    : v;

/** A4 across, the heading again on every page, numbers to the right. The font is inside, so Bangla joins as it should. */
export async function pdf(t: Table): Promise<Uint8Array> {
  // loaded only for a PDF: an ordinary email does not wait for it
  const [{ default: PDFDocument }, { FONT }] = await Promise.all([
    import('npm:pdfkit@0.17.2'),
    import('./font.ts'),
  ]);
  const packed = Uint8Array.from(atob(FONT), (c) => c.charCodeAt(0));
  const font = Buffer.from(
    await new Response(new Blob([packed]).stream().pipeThrough(new DecompressionStream('gzip')))
      .arrayBuffer(),
  );
  const margin = 28;
  // font: null keeps it from reading its own Latin fonts from a disk that is not there
  const doc = new PDFDocument({
    size: 'A4',
    layout: 'landscape',
    // no margin below: the page number sits there, and pdfkit would start a page of its own for it
    margins: { top: margin, left: margin, right: margin, bottom: 0 },
    font: null,
    info: { Title: t.title },
  });
  const parts: Uint8Array[] = [];
  doc.on('data', (c: Uint8Array) => parts.push(c));
  const end = new Promise<void>((ok, no) => {
    doc.on('end', ok);
    doc.on('error', no);
  });
  doc.registerFont('text', font).font('text');
  const width = doc.page.width - 2 * margin;
  const bottom = doc.page.height - margin - 14;
  const cols = t.head.length;
  const first = cols === 1 ? width : Math.max(width * 0.28, width / cols);
  const rest = cols === 1 ? 0 : (width - first) / (cols - 1);
  const x = (i: number) => margin + (i === 0 ? 0 : first + (i - 1) * rest);
  const w = (i: number) => (i === 0 ? first : rest) - 6;
  const number = t.head.map((_, i) => typeof (t.total[i] ?? null) === 'number');
  let y = margin;
  let page = 1;
  const foot = () =>
    doc.fontSize(7.5).fillColor('#777777')
      .text(String(page), margin, doc.page.height - margin - 10, {
        width,
        align: 'right',
        lineBreak: false,
      });
  const row = (cells: Cell[], strong: boolean) => {
    doc.fontSize(9);
    const text = cells.map(show);
    const height = Math.min(
      Math.max(...text.map((s, i) => doc.heightOfString(s || ' ', { width: w(i) }))),
      42,
    ) + 6;
    if (y + height > bottom) {
      foot();
      doc.addPage();
      page++;
      y = margin;
      row(t.head, true);
      doc.fontSize(9);
    }
    if (strong) doc.rect(margin, y, width, height).fill('#eef2fb');
    doc.fillColor('#111111');
    text.forEach((s, i) =>
      doc.text(s, x(i) + 3, y + 3, {
        width: w(i),
        height: height - 4,
        ellipsis: true,
        align: number[i] ? 'right' : 'left',
      })
    );
    y += height;
    doc.moveTo(margin, y).lineTo(margin + width, y).lineWidth(0.5).strokeColor('#cccccc').stroke();
  };
  doc.fontSize(15).fillColor('#111111').text(t.title, margin, y, { width });
  doc.fontSize(9).fillColor('#555555').text(t.sub, { width });
  y = doc.y + 8;
  row(t.head, true);
  for (const r of t.rows) row(r, false);
  row(t.total, true);
  foot();
  doc.end();
  await end;
  return new Uint8Array(Buffer.concat(parts));
}
