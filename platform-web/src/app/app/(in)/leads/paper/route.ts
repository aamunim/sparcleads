import { NextResponse, type NextRequest } from 'next/server';
import { serverSupabase } from '@/lib/supabase/server';
import { isPaperPath } from '@/lib/webActs';
import { getWebT, webState } from '@/lib/webSession';

export const dynamic = 'force-dynamic';

/** Opens a paper the applicant sent (D345). The bucket's own rule decides who may; the address works for one minute. */
export async function GET(req: NextRequest) {
  const t = await getWebT();
  const state = await webState();
  const supabase = await serverSupabase();
  const path = req.nextUrl.searchParams.get('path') ?? '';
  const no = (status: number) => new NextResponse(t('This paper cannot be opened.'), { status, headers: { 'content-type': 'text/plain; charset=utf-8' } });
  if (state.kind !== 'in' || !supabase) return no(403);
  if (!isPaperPath(path)) return no(404);
  const { data } = await supabase.storage.from('applicant-papers').createSignedUrl(path, 60);
  if (!data) return no(404);
  return NextResponse.redirect(data.signedUrl, { status: 302, headers: { 'cache-control': 'no-store', 'referrer-policy': 'no-referrer' } });
}
