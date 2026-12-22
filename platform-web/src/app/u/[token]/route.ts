import { fetchOptout, submitOptout } from '@/lib/optout';

// One-click unsubscribe (§5.6.7, RFC 8058, D315): the mail app POSTs here when someone taps
// "Unsubscribe" next to the sender; a person who opens the address gets the page with the choices.
type Ctx = { params: Promise<{ token: string }> };

export async function POST(req: Request, { params }: Ctx) {
  const out = await submitOptout((await params).token, false, req.headers.get('user-agent'));
  if (out.ok) return new Response('Unsubscribed', { status: 200 });
  return new Response(null, { status: out.error === 'unknown' ? 404 : out.error === 'busy' ? 429 : 503 });
}

export async function GET(req: Request, { params }: Ctx) {
  const { token } = await params;
  const info = await fetchOptout(token);
  if (info === null) return new Response('Try again later.', { status: 503 });
  if (info === 'unknown') return new Response('This link is not valid.', { status: 404 });
  return Response.redirect(new URL(`/i/${info.slug}/stop/${token}`, req.url), 302);
}
