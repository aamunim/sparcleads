import { NextResponse, type NextRequest } from 'next/server';
import { supabaseEnv } from '@/lib/supabase/env';
import { serverSupabase } from '@/lib/supabase/server';
import { canShow, isFileId } from '@/lib/webMedia';
import { getWebT, webState } from '@/lib/webSession';

export const dynamic = 'force-dynamic';
export const maxDuration = 60;

/** Opens a file of a lead (D374). The function `drive` asks the database with this person's own sign-in and reads it from Google Drive. */
export async function GET(req: NextRequest) {
  const t = await getWebT();
  const state = await webState();
  const supabase = await serverSupabase();
  const env = supabaseEnv();
  const id = req.nextUrl.searchParams.get('id') ?? '';
  const no = (status: number, why = 'This file cannot be opened.') => new NextResponse(t(why), { status, headers: { 'content-type': 'text/plain; charset=utf-8', 'cache-control': 'no-store' } });
  if (state.kind !== 'in' || !supabase || !env) return no(403);
  if (!isFileId(id)) return no(404);
  const { data } = await supabase.auth.getSession(); // the person was checked by webState; this is only their token to pass on
  if (!data.session) return no(403);
  const res = await fetch(`${env.url.replace(/\/+$/, '')}/functions/v1/drive/file?id=${id}`, {
    headers: { apikey: env.key, authorization: `Bearer ${data.session.access_token}` }, cache: 'no-store', signal: req.signal,
  }).catch(() => null);
  if (!res) return no(502, 'Google Drive could not be reached. Try again.');
  if (!res.ok) {
    const why = (await res.text()).slice(0, 200);
    return no(res.status, [409, 410, 502].includes(res.status) && why ? why : undefined);
  }
  const mime = res.headers.get('content-type') ?? '';
  const show = canShow(mime);
  return new NextResponse(res.body, {
    headers: {
      'content-type': show ? mime : 'application/octet-stream', 'content-disposition': show ? 'inline' : 'attachment',
      'cache-control': 'private, no-store', 'x-content-type-options': 'nosniff', 'referrer-policy': 'no-referrer',
    },
  });
}
