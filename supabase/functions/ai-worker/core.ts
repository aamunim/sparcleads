// Shared by the jobs: the worker's dependencies, PostgREST calls with the service role, and one AI call
// with its ledger entry or problem record.

import { AiError, type JsonAnswer, type JsonAsk, shortError } from './ai.ts';
import { claudeJson } from './claude.ts';
import { geminiJson } from './gemini.ts';

export type Env = {
  SUPABASE_URL?: string;
  SUPABASE_SERVICE_ROLE_KEY?: string;
  PUSH_SEND_SECRET?: string;
};

export type Deps = {
  env: Env;
  fetch: typeof fetch;
  now: () => number;
  /** Keeps background work alive after the answer (EdgeRuntime.waitUntil on Supabase). */
  defer: (work: Promise<unknown>) => void;
};

export type Provider = 'claude' | 'gemini';

export async function rpc(deps: Deps, name: string, body: unknown): Promise<unknown> {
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
  const text = await res.text();
  return text ? JSON.parse(text) : null;
}

/** One JSON answer from one provider; problems are recorded, usage goes to the ledger. */
export async function ask(
  deps: Deps,
  institutionId: string,
  feature: string,
  provider: Provider,
  key: string,
  q: JsonAsk,
): Promise<JsonAnswer> {
  try {
    const a = provider === 'claude'
      ? await claudeJson(key, deps.fetch, q)
      : await geminiJson(key, deps.fetch, q);
    await rpc(deps, 'ai_worker_usage', {
      p_institution_id: institutionId,
      p_feature: feature,
      p_provider: provider,
      p_model: a.model,
      p_in: a.usage.in,
      p_out: a.usage.out,
      p_cache_read: a.usage.cacheRead,
      p_cache_write: a.usage.cacheWrite,
    });
    return a;
  } catch (e) {
    const err = e instanceof AiError ? e : new AiError('error', shortError(e));
    if (err.problem !== 'error' || provider === 'claude') {
      await rpc(deps, 'ai_worker_problem', {
        p_institution_id: institutionId,
        p_provider: provider,
        p_problem: err.problem,
        p_error: err.message,
        p_pause_minutes: err.pauseMinutes ?? null,
      });
    }
    throw err;
  }
}
