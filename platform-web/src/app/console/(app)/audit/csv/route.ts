import { NextResponse, type NextRequest } from 'next/server';
import { auditArgs, auditCsv } from '@/lib/console';
import { getT } from '@/lib/consoleLang';
import { serverSupabase } from '@/lib/supabase/server';

// The audit list as CSV, up to 1000 rows with the same filters (§8.4.9).
export async function GET(req: NextRequest) {
  const supabase = await serverSupabase();
  if (!supabase) return new NextResponse('Not configured', { status: 503 });
  const q = Object.fromEntries(req.nextUrl.searchParams.entries());
  const { data, error } = await supabase.rpc('platform_audit_list', auditArgs(q, 1000));
  if (error) return new NextResponse((await getT())(error.message), { status: 403 });
  return new NextResponse(auditCsv((data ?? []) as never), {
    headers: { 'content-type': 'text/csv; charset=utf-8', 'content-disposition': 'attachment; filename="platform-audit.csv"' },
  });
}
