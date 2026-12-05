// The Supervisor chat (spec §7.3 7.8): claims up to 3 waiting replies. For each, step 1 asks the AI which
// reads it needs (up to 3 from a fixed list), the database reads them for the Super Admin (phones masked),
// and step 2 asks for a Bangla answer with links and actions. A cut-short answer is tried once more with
// double the room. The database keeps only links and actions about real leads and people.

import { AiError, type JsonAnswer, shortError } from './ai.ts';
import { ask, type Deps, type Provider, rpc } from './core.ts';

export type ChatJob = {
  id: string;
  institution_id: string;
  chat_id: string;
  mode: 'claude' | 'gemini' | 'gemini_then_claude' | 'compare';
  providers: Provider[];
  keys: Partial<Record<Provider, string>>;
  model: string;
  effort: 'low' | 'medium' | 'high';
  gemini_model: string | null;
  context: Record<string, unknown>;
};

export const READS = [
  'overview',
  'team',
  'person',
  'lead',
  'pipeline',
  'forecast',
  'objections',
  'not_now',
  'fees',
  'bank',
  'findings',
  'reports',
  'activity',
] as const;

const str = { type: 'string' };

const PLAN_SCHEMA = {
  type: 'object',
  additionalProperties: false,
  required: ['reads'],
  properties: {
    reads: {
      type: 'array',
      maxItems: 5,
      items: {
        type: 'object',
        additionalProperties: false,
        required: ['kind', 'query'],
        properties: {
          kind: { type: 'string', enum: [...READS] },
          query: { type: 'string', description: 'A name or student ID for person / lead; else ""' },
        },
      },
    },
  },
};

const ANSWER_SCHEMA = {
  type: 'object',
  additionalProperties: false,
  required: ['answer', 'links', 'actions', 'memory'],
  properties: {
    answer: {
      type: 'string',
      description: 'The answer in Bangla, short paragraphs and "- " points',
    },
    links: {
      type: 'array',
      maxItems: 8,
      items: {
        type: 'object',
        additionalProperties: false,
        required: ['type', 'id', 'name'],
        properties: { type: { type: 'string', enum: ['lead', 'person'] }, id: str, name: str },
      },
    },
    actions: {
      type: 'array',
      maxItems: 5,
      items: {
        type: 'object',
        additionalProperties: false,
        required: ['type', 'lead_id', 'lead_ids', 'to', 'due_at', 'note', 'text'],
        properties: {
          type: { type: 'string', enum: ['follow_up', 'hand_over', 'message'] },
          lead_id: { type: 'string', description: 'follow_up: the lead id; else ""' },
          lead_ids: { type: 'array', items: str, description: 'hand_over: lead ids; else []' },
          to: { type: 'string', description: 'hand_over / message: the person id; else ""' },
          due_at: {
            type: 'string',
            description: 'follow_up: YYYY-MM-DD HH:MM local time; else ""',
          },
          note: str,
          text: { type: 'string', description: 'message: what to tell the person; else ""' },
        },
      },
    },
    memory: { type: 'string', description: 'A short summary of this chat so far, for later turns' },
  },
};

const BASE = [
  'You are the AI admission supervisor of a college in Bangladesh, talking with its Super Admin.',
  'You only know what the reads give you. Never invent leads, people, numbers or facts.',
];

export function planSystem(): string {
  return [
    ...BASE,
    'Pick the reads you need to answer the last question in "history" (at most 3):',
    '- overview: today, last 30 days and all-time picture',
    '- team: each person this week',
    '- person: one person (query = their name)',
    '- lead: a student (query = name or student ID)',
    '- pipeline, forecast (targets this month), objections (why students hesitate, with our answers),',
    '  not_now (reasons this month), fees, bank (Lead Bank), findings (open supervisor issues),',
    '  reports (latest AI reports), activity (calls and admissions, last 7 days)',
    'For small talk or a question about the chat itself, pick none.',
  ].join('\n');
}

export function answerSystem(): string {
  return [
    ...BASE,
    'Answer the last question in "history" in simple Bangla from "reads". Be short and practical: a',
    'sentence or two, then "- " points. Say plainly when the reads do not show something.',
    '- links: leads and people you mention, with the ids from the reads or "people" (at most 8).',
    '- actions: only when a clear next step helps, and only with ids from the reads or "people":',
    '  follow_up (a call to plan; due_at in local time, after "now"), hand_over (leads to another',
    '  person), message (a short note to a person). The Super Admin confirms each one first.',
    '- memory: one or two lines on what this chat is about so far.',
  ].join('\n');
}

type Plan = { kind: string; query: string }[];

function cleanPlan(data: unknown): Plan {
  const reads = (data as { reads?: unknown })?.reads;
  if (!Array.isArray(reads)) return [];
  return reads
    .filter((r) => r && typeof r.kind === 'string' && (READS as readonly string[]).includes(r.kind))
    .map((r) => ({
      kind: r.kind as string,
      query: typeof r.query === 'string' ? r.query.slice(0, 80) : '',
    }))
    .slice(0, 3);
}

/** The answer with empty fields of each action dropped. Exported for tests. */
export function cleanAnswer(data: unknown): Record<string, unknown> | null {
  const d = data as Record<string, unknown>;
  const answer = typeof d?.answer === 'string' ? d.answer.trim() : '';
  if (!answer) return null;
  const actions = Array.isArray(d.actions)
    ? d.actions.map((a) =>
      Object.fromEntries(
        Object.entries(a ?? {}).filter((
          [, v],
        ) => (Array.isArray(v) ? v.length > 0 : v !== '' && v != null)),
      )
    )
    : [];
  return {
    answer: answer.slice(0, 12000),
    links: Array.isArray(d.links) ? d.links.slice(0, 8) : [],
    actions,
    memory: typeof d.memory === 'string' ? d.memory.slice(0, 2000) : '',
  };
}

async function oneCall(
  deps: Deps,
  j: ChatJob,
  provider: Provider,
  system: string,
  user: unknown,
  schema: Record<string, unknown>,
  maxTokens: number,
): Promise<JsonAnswer> {
  const key = j.keys[provider];
  if (!key) throw new AiError('key_refused', 'No key for this AI.');
  const model = provider === 'claude' ? j.model : j.gemini_model;
  if (!model) throw new AiError('error', 'No Gemini model.');
  const q = { model, effort: j.effort, system, user: JSON.stringify(user), schema, maxTokens };
  try {
    return await ask(deps, j.institution_id, 'supervisor_chat', provider, key, q);
  } catch (e) {
    // a cut-short answer gets one more try with double the room
    if (e instanceof AiError && /cut short/i.test(e.message)) {
      return await ask(deps, j.institution_id, 'supervisor_chat', provider, key, {
        ...q,
        maxTokens: maxTokens * 2,
      });
    }
    throw e;
  }
}

async function withProvider(deps: Deps, j: ChatJob, provider: Provider): Promise<void> {
  const plan = cleanPlan(
    (await oneCall(deps, j, provider, planSystem(), j.context, PLAN_SCHEMA, 600)).data,
  );
  const reads = plan.length
    ? await rpc(deps, 'sup_chat_read', { p_message: j.id, p_reads: plan })
    : [];
  const a = await oneCall(
    deps,
    j,
    provider,
    answerSystem(),
    { ...j.context, reads },
    ANSWER_SCHEMA,
    3000,
  );
  const answer = cleanAnswer(a.data);
  if (!answer) throw new AiError('error', 'The answer was empty.');
  await rpc(deps, 'sup_chat_save', {
    p_message: j.id,
    p_provider: provider,
    p_model: a.model,
    p_answer: answer,
    p_sources: plan.map((p) => p.kind),
  });
}

function toAi(e: unknown): AiError {
  return e instanceof AiError ? e : new AiError('error', shortError(e));
}

/** Works one waiting reply. Exported for tests. */
export async function runChat(deps: Deps, j: ChatJob): Promise<void> {
  const order = j.mode === 'compare'
    ? [...j.providers].sort((a, b) => (a === 'claude' ? -1 : b === 'claude' ? 1 : 0))
    : j.providers;
  const errors: AiError[] = [];
  for (const p of order) {
    try {
      await withProvider(deps, j, p);
      return;
    } catch (e) {
      errors.push(toAi(e));
    }
  }
  const msg = errors.map((e) => e.message).join(' · ').slice(0, 480) || 'No AI could answer.';
  if (errors.length && errors.every((e) => e.problem !== 'error')) {
    await rpc(deps, 'sup_chat_release', { p_message: j.id, p_error: msg });
  } else {
    await rpc(deps, 'sup_chat_fail', { p_message: j.id, p_error: msg, p_retry: true });
  }
}

export async function runChats(deps: Deps): Promise<number> {
  const jobs = (await rpc(deps, 'sup_chat_claim', { p_limit: 3 })) as ChatJob[];
  await Promise.all(jobs.map((j) =>
    runChat(deps, j).catch(async (e) => {
      console.error('chat failed', shortError(e));
      await rpc(deps, 'sup_chat_fail', { p_message: j.id, p_error: shortError(e), p_retry: true })
        .catch(() => {});
    })
  ));
  return jobs.length;
}
