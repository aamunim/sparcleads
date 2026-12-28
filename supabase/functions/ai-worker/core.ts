// Shared by the jobs: the worker's dependencies, PostgREST calls with the service role, and one AI call
// with its ledger entry or problem record.

import { AiError, type JsonAnswer, type JsonAsk, shortError, type Usage } from './ai.ts';
import { claudeJson } from './claude.ts';
import { geminiJson } from './gemini.ts';

export type Env = {
  SUPABASE_URL?: string;
  SUPABASE_SERVICE_ROLE_KEY?: string;
  PUSH_SEND_SECRET?: string;
  /** The platform's own keys, for institutions that pay with AI credit (D321). */
  PLATFORM_AI_ANTHROPIC_KEY?: string;
  PLATFORM_AI_GEMINI_KEY?: string;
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

/** What the database sends as the key when an institution uses the platform's AI. */
export const PLATFORM = 'platform';

function realKey(deps: Deps, provider: Provider, key: string): string {
  if (key !== PLATFORM) return key;
  const own = provider === 'claude'
    ? deps.env.PLATFORM_AI_ANTHROPIC_KEY
    : deps.env.PLATFORM_AI_GEMINI_KEY;
  if (!own) throw new AiError('error', 'The platform AI is not set up.');
  return own;
}

function used(
  deps: Deps,
  institutionId: string,
  feature: string,
  provider: Provider,
  s: { model: string; usage: Usage },
  failed = false,
): Promise<unknown> {
  return rpc(deps, 'ai_worker_usage', {
    p_institution_id: institutionId,
    p_feature: feature,
    p_provider: provider,
    p_model: s.model,
    p_in: s.usage.in,
    p_out: s.usage.out,
    p_cache_read: s.usage.cacheRead,
    p_cache_write: s.usage.cacheWrite,
    ...(failed ? { p_failed: true } : {}),
  });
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
    const k = realKey(deps, provider, key);
    const a = provider === 'claude'
      ? await claudeJson(k, deps.fetch, q)
      : await geminiJson(k, deps.fetch, q);
    await used(deps, institutionId, feature, provider, a);
    return a;
  } catch (e) {
    const err = e instanceof AiError ? e : new AiError('error', shortError(e));
    // an answer cut short was still paid for: the monthly budget must see it (D396)
    if (err.spent) await used(deps, institutionId, feature, provider, err.spent, true);
    if (err.problem !== 'error' || provider === 'claude') {
      // a refused platform key is not the institution's fault: rest for a while, never "your key is refused"
      const mine = key !== PLATFORM;
      const sticky = err.problem === 'key_refused' || err.problem === 'no_credit';
      if (!mine && sticky) console.error('platform AI key problem', provider, err.problem);
      await rpc(deps, 'ai_worker_problem', {
        p_institution_id: institutionId,
        p_provider: provider,
        p_problem: mine || !sticky ? err.problem : 'error',
        p_error: mine || !sticky ? err.message : 'The platform AI is resting.',
        p_pause_minutes: err.pauseMinutes ?? (!mine && sticky ? 30 : null),
      });
    }
    throw err;
  }
}
