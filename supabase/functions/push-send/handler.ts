// push-send: woken by private.push_dispatch() (pg_net) when notices are due. Claims them, sends
// one FCM message per phone, reports the results back (spec §1.15 §3.6 with the FCM additions).

import { accessToken, type Notice, parseServiceAccount, sendOne } from './fcm.ts';

export type Env = {
  SUPABASE_URL?: string;
  SUPABASE_SERVICE_ROLE_KEY?: string;
  PUSH_SEND_SECRET?: string;
  FCM_SERVICE_ACCOUNT_JSON?: string;
};

export type Deps = { env: Env; fetch: typeof fetch; now: () => number };

type Report = {
  id: string;
  accepted: number;
  failed: number;
  message_id?: string;
  retry?: boolean;
  no_service?: boolean;
  ok_tokens: string[];
  bad_tokens: string[];
  token_errors: Record<string, string>;
};

function sameSecret(a: string, b: string): boolean {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
}

async function rpc(deps: Deps, name: string, body: unknown): Promise<unknown> {
  const res = await deps.fetch(`${deps.env.SUPABASE_URL}/rest/v1/rpc/${name}`, {
    method: 'POST',
    headers: {
      apikey: deps.env.SUPABASE_SERVICE_ROLE_KEY!,
      authorization: `Bearer ${deps.env.SUPABASE_SERVICE_ROLE_KEY}`,
      'content-type': 'application/json',
    },
    body: JSON.stringify(body),
  });
  if (!res.ok) throw new Error(`${name} failed: ${res.status}`);
  return await res.json();
}

const MAX_ROUNDS = 5;

export async function handle(req: Request, deps: Deps): Promise<Response> {
  if (req.method !== 'POST') return new Response(null, { status: 405 });
  const secret = deps.env.PUSH_SEND_SECRET ?? '';
  if (!secret || !sameSecret(req.headers.get('x-push-secret') ?? '', secret)) {
    return new Response('unauthorized', { status: 401 });
  }
  if (!deps.env.SUPABASE_URL || !deps.env.SUPABASE_SERVICE_ROLE_KEY) {
    return new Response('not configured', { status: 500 });
  }
  const sa = parseServiceAccount(deps.env.FCM_SERVICE_ACCOUNT_JSON);
  let sent = 0;
  for (let round = 0; round < MAX_ROUNDS; round++) {
    const batch = (await rpc(deps, 'push_claim_batch', { p_limit: 200 })) as Notice[];
    if (batch.length === 0) break;
    let bearer: string | null = null;
    if (sa) {
      try {
        bearer = await accessToken(sa, deps.fetch, deps.now);
      } catch {
        bearer = null;
      }
    }
    const reports: Report[] = await Promise.all(batch.map(async (n) => {
      const r: Report = {
        id: n.id,
        accepted: 0,
        failed: 0,
        ok_tokens: [],
        bad_tokens: [],
        token_errors: {},
      };
      if (!sa) return { ...r, no_service: true };
      if (!bearer) return { ...r, retry: true };
      const outcomes = await Promise.all(
        n.tokens.map((t) => sendOne(sa, bearer!, n, t, deps.fetch)),
      );
      outcomes.forEach((o, i) => {
        const token = n.tokens[i];
        if (o.kind === 'ok') {
          r.accepted++;
          r.ok_tokens.push(token);
          r.message_id ??= o.messageId;
        } else {
          r.failed++;
          if (o.kind === 'bad_token') r.bad_tokens.push(token);
          else r.token_errors[token] = o.error;
          if (o.kind === 'retry') r.retry = true;
        }
      });
      // retry only when nothing reached a phone
      if (r.accepted > 0) r.retry = false;
      return r;
    }));
    await rpc(deps, 'push_report', { p_results: reports });
    sent += batch.length;
  }
  return Response.json({ notices: sent });
}
