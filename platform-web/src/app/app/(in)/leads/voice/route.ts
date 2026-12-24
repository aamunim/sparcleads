import { NextResponse, type NextRequest } from 'next/server';
import { serverSupabase } from '@/lib/supabase/server';
import { isVoicePath } from '@/lib/webMedia';
import { getWebT, webState } from '@/lib/webSession';

export const dynamic = 'force-dynamic';

/** Plays a voice note (D374). The bucket's own rule decides who may; the address lasts an hour, so that a long one can be paused. */
export async function GET(req: NextRequest) {
  const t = await getWebT();
  const state = await webState();
  const supabase = await serverSupabase();
  const path = req.nextUrl.searchParams.get('path') ?? '';
  const no = (status: number) => new NextResponse(t('This voice note cannot be played.'), { status, headers: { 'content-type': 'text/plain; charset=utf-8' } });
  if (state.kind !== 'in' || !supabase) return no(403);
  if (!isVoicePath(path)) return no(404);
  const { data } = await supabase.storage.from('lead-media').createSignedUrl(path, 3600);
  if (!data) return no(404);
  return NextResponse.redirect(data.signedUrl, { status: 302, headers: { 'cache-control': 'no-store', 'referrer-policy': 'no-referrer' } });
}
