// ai-worker: woken by private.ai_kick() (pg_net, cron `ai-tick` and right after an action). It answers
// at once and does the work in the background: key tests now; lead chance, admission credit and the
// supervisor plug in as more jobs (spec §7.1 6.2). Every call is reported to the ledger.

import { AiError, type JsonAnswer, type JsonAsk, type Problem, shortError } from './ai.ts';
import { claudeJson, claudeTest } from './claude.ts';
import { geminiJson, geminiTest } from './gemini.ts';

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

function sameSecret(a: string, b: string): boolean {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
}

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

type TestJob = { institution_id: string; provider: Provider; key: string };

async function runTests(deps: Deps): Promise<number> {
  const jobs = (await rpc(deps, 'ai_worker_tests_claim', { p_limit: 10 })) as TestJob[];
  await Promise.all(jobs.map(async (j) => {
    let ok = false;
    let problem: Problem | null = null;
    let error: string | null = null;
    let models: string[] | null = null;
    try {
      if (j.provider === 'claude') await claudeTest(j.key, deps.fetch);
      else models = await geminiTest(j.key, deps.fetch);
      ok = true;
    } catch (e) {
      const err = e instanceof AiError ? e : new AiError('error', shortError(e));
      problem = err.problem;
      error = err.message;
    }
    await rpc(deps, 'ai_worker_test_done', {
      p_institution_id: j.institution_id,
      p_provider: j.provider,
      p_ok: ok,
      p_problem: problem,
      p_error: error,
      p_models: models,
    });
  }));
  return jobs.length;
}

/** The jobs, in order. Each returns how many items it handled; a round with nothing done ends the run. */
export const JOBS: ((deps: Deps) => Promise<number>)[] = [runTests];

const RUN_MS = 45_000;

export async function work(deps: Deps): Promise<number> {
  const start = deps.now();
  let total = 0;
  while (deps.now() - start < RUN_MS) {
    let done = 0;
    for (const job of JOBS) {
      try {
        done += await job(deps);
      } catch (e) {
        console.error('ai-worker job failed', shortError(e));
      }
    }
    total += done;
    if (done === 0) break;
  }
  return total;
}

export function handle(req: Request, deps: Deps): Response {
  if (req.method !== 'POST') return new Response(null, { status: 405 });
  const secret = deps.env.PUSH_SEND_SECRET ?? '';
  if (!secret || !sameSecret(req.headers.get('x-ai-secret') ?? '', secret)) {
    return new Response('unauthorized', { status: 401 });
  }
  if (!deps.env.SUPABASE_URL || !deps.env.SUPABASE_SERVICE_ROLE_KEY) {
    return new Response('not configured', { status: 500 });
  }
  deps.defer(work(deps));
  return new Response('working', { status: 202 });
}
