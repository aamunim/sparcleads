import { NextResponse, type NextRequest } from 'next/server';
import { serverSupabase } from '@/lib/supabase/server';
import { EXPORT_HEADER, EXPORT_MAX, EXPORT_PAGE, exportFilters, toCsv } from '@/lib/webExport';
import { leadViews } from '@/lib/webLookups';
import { todayIn } from '@/lib/webReports';
import { getWebT, webState } from '@/lib/webSession';

export const dynamic = 'force-dynamic';

/** The leads the page shows, as a file (D347). The database checks the right, and every export is written down as in the app. */
export async function GET(req: NextRequest) {
  const t = await getWebT();
  const state = await webState();
  const supabase = await serverSupabase();
  const no = (message: string, status = 400) => new NextResponse(t(message), { status, headers: { 'content-type': 'text/plain; charset=utf-8', 'cache-control': 'no-store' } });
  if (state.kind !== 'in' || !supabase) return no('The website is not open for you', 403);
  const q = Object.fromEntries(req.nextUrl.searchParams.entries());
  const view = q.view ? (await leadViews()).find((v) => v.id === q.view) : null;
  if (view === undefined) return no('This view is gone, or no longer shared with you.');
  const filters = exportFilters(q, state.boot.profile.id, view) as never;
  const [count, own] = await Promise.all([supabase.rpc('export_count', { p_filters: filters }), supabase.rpc('export_own_columns')]);
  const bad = count.error ?? own.error;
  if (bad) return no(bad.message, 403);
  const total = Number(count.data);
  if (total > EXPORT_MAX) return no('These are too many leads for one file. Choose fewer with the filters.');
  const rows: unknown[][] = [];
  while (rows.length < total) {
    const { data, error } = await supabase.rpc('export_leads', { p_filters: filters, p_offset: rows.length, p_limit: EXPORT_PAGE, p_own: true });
    if (error) return no(error.message);
    const page = data as unknown as unknown[][];
    if (!page.length) break; // some were taken away meanwhile
    rows.push(...page);
  }
  const header = [...EXPORT_HEADER, ...((own.data ?? []) as unknown as { header: string }[]).map((x) => x.header)];
  const log = await supabase.rpc('log_export', { p_row_count: rows.length, p_filters: filters, p_columns: header, p_device: 'Website' });
  if (log.error) return no(log.error.message); // no file without its line in the log
  const stamp = todayIn('Asia/Dhaka');
  // sent in parts: a file of thousands of leads is larger than one answer may be on the host
  const all = [header, ...rows];
  const text = new TextEncoder();
  let i = 0;
  const body = new ReadableStream<Uint8Array>({
    pull(c) {
      if (i < all.length) c.enqueue(text.encode(toCsv(all.slice(i, i += EXPORT_PAGE), i === EXPORT_PAGE)));
      else c.close();
    },
  });
  return new NextResponse(body, {
    headers: { 'content-type': 'text/csv; charset=utf-8', 'content-disposition': `attachment; filename="leads-${stamp}.csv"`, 'cache-control': 'no-store' },
  });
}
