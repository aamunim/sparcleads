import { cookies } from 'next/headers';
import { MAX_FILE, SELF_TOKEN, sessionCookie } from '@/lib/selfService';

// A paper from the applicant's page (D316). The session is in an HttpOnly cookie, so the file comes
// here first and goes on to the self-upload function, which checks the link, the session and the file.
type Ctx = { params: Promise<{ token: string }> };
const answer = (error: string) => Response.json({ ok: false, error });

export async function POST(req: Request, { params }: Ctx) {
  const { token } = await params;
  const base = process.env.NEXT_PUBLIC_SUPABASE_URL;
  const key = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY;
  if (!base || !key) return answer('network');
  if (!SELF_TOKEN.test(token)) return answer('closed');
  const session = (await cookies()).get(sessionCookie(token).name)?.value;
  if (!session) return answer('code');
  if (Number(req.headers.get('content-length') ?? 0) > MAX_FILE + 20_000) return answer('size');
  try {
    const form = await req.formData();
    const file = form.get('file');
    const paper = form.get('paper');
    if (!(file instanceof File) || typeof paper !== 'string') return answer('type');
    if (file.size > MAX_FILE) return answer('size');
    const on = new FormData();
    on.set('token', token);
    on.set('session', session);
    on.set('paper', paper);
    on.set('file', file, file.name);
    const res = await fetch(`${base}/functions/v1/self-upload`, {
      method: 'POST',
      headers: { apikey: key, authorization: `Bearer ${key}` },
      body: on,
      cache: 'no-store',
    });
    const out = (await res.json()) as { ok?: boolean; error?: string };
    return out.ok === true ? Response.json({ ok: true }) : answer(out.error ?? 'network');
  } catch {
    return answer('network');
  }
}
