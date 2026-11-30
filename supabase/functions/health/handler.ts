// Liveness probe used by the staging and production smoke tests (§0.12.4).
// It touches no database and no secret.
export const VERSION = '0.1.0';

export function handle(req: Request, now: () => Date = () => new Date()): Response {
  if (req.method !== 'GET') {
    return new Response(null, { status: 405, headers: { allow: 'GET' } });
  }
  const body = { ok: true, version: VERSION, time: now().toISOString() };
  return Response.json(body, { headers: { 'cache-control': 'no-store' } });
}
