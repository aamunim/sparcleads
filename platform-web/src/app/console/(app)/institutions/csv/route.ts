import { NextResponse, type NextRequest } from 'next/server';
import { institutionListArgs, institutionsCsv, type InstitutionRow } from '@/lib/console';
import { getT } from '@/lib/consoleLang';
import { serverSupabase } from '@/lib/supabase/server';

// The institutions list as CSV, up to 1000 rows with the same filters (§8.4.3; needs platform.export).
export async function GET(req: NextRequest) {
  const supabase = await serverSupabase();
  if (!supabase) return new NextResponse('Not configured', { status: 503 });
  const q = Object.fromEntries(req.nextUrl.searchParams.entries());
  const { data, error } = await supabase.rpc('platform_institutions_list', { p: institutionListArgs({ ...q, page: '1' }, 1000) as never });
  if (error) return new NextResponse((await getT())(error.message), { status: 403 });
  const rows = ((data as { rows?: InstitutionRow[] } | null)?.rows ?? []) as InstitutionRow[];
  return new NextResponse(institutionsCsv(rows), {
    headers: { 'content-type': 'text/csv; charset=utf-8', 'content-disposition': 'attachment; filename="institutions.csv"' },
  });
}
