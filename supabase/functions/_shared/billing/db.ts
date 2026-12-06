// Calls the billing functions in the database as the service role (they are not granted to anyone else).

export type DbEnv = { SUPABASE_URL?: string; SUPABASE_SERVICE_ROLE_KEY?: string };

export class DbError extends Error {
  constructor(message: string, readonly code: string | null, readonly status: number) {
    super(message);
  }
}

export async function rpc<T>(
  env: DbEnv,
  fetcher: typeof fetch,
  name: string,
  args: Record<string, unknown>,
): Promise<T> {
  if (!env.SUPABASE_URL || !env.SUPABASE_SERVICE_ROLE_KEY) {
    throw new DbError('The function is not configured.', null, 500);
  }
  const res = await fetcher(`${env.SUPABASE_URL}/rest/v1/rpc/${name}`, {
    method: 'POST',
    headers: {
      apikey: env.SUPABASE_SERVICE_ROLE_KEY,
      authorization: `Bearer ${env.SUPABASE_SERVICE_ROLE_KEY}`,
      'content-type': 'application/json',
    },
    body: JSON.stringify(args),
  });
  const text = await res.text();
  const body = text ? JSON.parse(text) : null;
  if (!res.ok) {
    throw new DbError(String(body?.message ?? 'Database error.'), body?.code ?? null, res.status);
  }
  return body as T;
}
