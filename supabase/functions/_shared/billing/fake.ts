// Test helper: a fetch that answers by URL path, and records what was sent. No network.

export type Call = { url: string; headers: Record<string, string>; body: unknown };

export function fakeFetch(routes: Record<string, (body: Record<string, unknown>) => unknown>) {
  const calls: Call[] = [];
  const fetcher = ((input: string | URL | Request, init?: RequestInit) => {
    const url = String(input);
    const body = init?.body ? JSON.parse(String(init.body)) : {};
    calls.push({ url, headers: Object.fromEntries(new Headers(init?.headers).entries()), body });
    const key = Object.keys(routes).find((k) => url.endsWith(k));
    if (!key) return Promise.resolve(Response.json({ message: 'no route' }, { status: 404 }));
    const out = routes[key](body);
    if (out instanceof Response) return Promise.resolve(out);
    if (out instanceof Error) return Promise.reject(out);
    return Promise.resolve(Response.json(out));
  }) as typeof fetch;
  return { calls, fetcher };
}

// Not real credentials: placeholders for the mocked bKash sandbox.
export const BKASH_ENV = {
  PLATFORM_BKASH_BASE_URL: 'https://tokenized.sandbox.bka.sh/v1.2.0-beta',
  PLATFORM_BKASH_APP_KEY: 'app-key',
  PLATFORM_BKASH_APP_SECRET: 'app-secret',
  PLATFORM_BKASH_USERNAME: 'user',
  PLATFORM_BKASH_PASSWORD: 'pass',
};

export const DB_ENV = { SUPABASE_URL: 'https://db.example', SUPABASE_SERVICE_ROLE_KEY: 'service' };
