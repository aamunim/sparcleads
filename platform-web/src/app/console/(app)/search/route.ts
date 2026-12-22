import { NextResponse, type NextRequest } from 'next/server';
import { institutionListArgs, type InstitutionRow } from '@/lib/console';
import { getT } from '@/lib/consoleLang';
import { serverSupabase } from '@/lib/supabase/server';

type Invoice = { id: string; number: string; institution_id: string; institution: string; status: string; total: number; page_path: string };

// The command palette's live search (D222): institutions by name, short id, owner email or phone, and
// invoices by number. Permissions are the RPCs' own; nothing is returned without a platform session.
export async function GET(req: NextRequest) {
  const q = (req.nextUrl.searchParams.get('q') ?? '').trim().slice(0, 80);
  if (q.length < 2) return NextResponse.json({ institutions: [], invoices: [] });
  const supabase = await serverSupabase();
  if (!supabase) return NextResponse.json({ institutions: [], invoices: [] }, { status: 503 });
  const looksLikeInvoice = /\d{3,}/.test(q) && /^[A-Za-z]{0,4}[-\s]?\d{2,4}[-\s]?\d*$/.test(q);
  const [list, inv] = await Promise.all([
    supabase.rpc('platform_institutions_list', { p: institutionListArgs({ q, sort: 'name' }, 6) as never }),
    looksLikeInvoice ? supabase.rpc('platform_invoices', {}) : Promise.resolve({ data: [], error: null }),
  ]);
  if (list.error) return NextResponse.json({ error: (await getT())(list.error.message) }, { status: 403 });
  const rows = ((list.data as { rows?: InstitutionRow[] } | null)?.rows ?? []).map((r) => ({
    id: r.id, name: r.name, short_id: r.short_id, status: r.status,
  }));
  const needle = q.replace(/\s/g, '').toUpperCase();
  const invoices = ((inv.data ?? []) as unknown as Invoice[])
    .filter((i) => i.number.toUpperCase().includes(needle))
    .slice(0, 5)
    .map((i) => ({ id: i.id, number: i.number, institution: i.institution, institution_id: i.institution_id, status: i.status, total: i.total }));
  return NextResponse.json({ institutions: rows, invoices }, { headers: { 'cache-control': 'no-store' } });
}
