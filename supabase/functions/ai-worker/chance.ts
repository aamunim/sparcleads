// AI lead chance (spec §7.1 6.4, §7.2): claims up to 3 looks, asks the AI(s) of the institution's mode and
// saves each answer. In compare mode both answer in parallel and Claude's counts; in gemini_then_claude
// Claude is asked only when Gemini cannot answer. A busy or resting AI gives the look back without
// counting a try; a bad answer is tried again later (up to 3 tries).

import { AiError, type JsonAnswer, shortError } from './ai.ts';
import { ask, type Deps, type Provider, rpc } from './core.ts';

export type ChanceJob = {
  institution_id: string;
  lead_id: string;
  kind: string;
  mode: 'claude' | 'gemini' | 'gemini_then_claude' | 'compare';
  providers: Provider[];
  keys: Partial<Record<Provider, string>>;
  model: string;
  effort: 'low' | 'medium' | 'high';
  gemini_model: string | null;
  guidance: string;
  input: unknown;
};

const OBJECTION_KINDS = [
  'fee',
  'family',
  'distance',
  'time',
  'other_college',
  'job',
  'doubt',
  'documents',
  'other',
];

const str = { type: 'string' };
const strList = { type: 'array', items: str };

/** The answer's shape (kept to what both Claude and Gemini structured output accept). */
export const CHANCE_SCHEMA = {
  type: 'object',
  additionalProperties: false,
  required: [
    'chance',
    'summary',
    'good',
    'risks',
    'objections',
    'actions',
    'script',
    'best_time',
    'next_call_days',
    'next_call_why',
  ],
  properties: {
    chance: { type: 'integer', description: '0 to 100: how likely this lead is to take admission' },
    summary: { type: 'string', description: 'Two or three short sentences' },
    good: strList,
    risks: strList,
    objections: {
      type: 'array',
      items: {
        type: 'object',
        additionalProperties: false,
        required: ['kind', 'detail'],
        properties: { kind: { type: 'string', enum: OBJECTION_KINDS }, detail: str },
      },
    },
    actions: {
      type: 'array',
      items: {
        type: 'object',
        additionalProperties: false,
        required: ['action', 'why'],
        properties: { action: str, why: str },
      },
    },
    script: {
      type: 'array',
      items: {
        type: 'object',
        additionalProperties: false,
        required: ['situation', 'lines'],
        properties: { situation: str, lines: strList },
      },
    },
    best_time: str,
    next_call_days: { type: 'integer' },
    next_call_why: str,
  },
} as const;

export function chanceSystem(guidance: string): string {
  return [
    'You help the admission team of a college in Bangladesh decide which leads (students who asked about',
    'admission) to work on. From the story of one lead, estimate the chance (0–100) that this lead takes',
    'admission this session, and say why.',
    '',
    'Rules:',
    '- Use only what the story shows. People are codes (P1, P2…); phone numbers and e-mails are hidden.',
    '- Weigh: answered calls and talk time, interest shown in notes, campus visits, fee talks and payments,',
    '  papers, missed next calls, long silences, objections, and how often similar leads were admitted.',
    '- A lead never reached, or silent for weeks, is cold. Paid or visited with clear intent is hot.',
    '- summary, good, risks, objections, actions, best_time and next_call_why: short, plain English.',
    '- script: 1–3 situations the counsellor may face (e.g. "Fee is too high"), each with 2–4 short lines to',
    '  say in Bangla, polite and natural.',
    '- actions: 1–3 next steps, most useful first.',
    '- best_time: when this lead usually answers (from answered_hours), or "Unknown".',
    '- next_call_days: in how many days to call next (0 = today).',
    '- Never invent facts, never include phone numbers or e-mails.',
    ...(guidance.trim() ? ['', 'What the college says about itself:', guidance.trim()] : []),
  ].join('\n');
}

function valid(data: unknown): data is { chance: number } {
  const d = data as { chance?: unknown };
  return typeof d?.chance === 'number' && Number.isFinite(d.chance) && d.chance >= 0 &&
    d.chance <= 100;
}

async function askOne(deps: Deps, j: ChanceJob, provider: Provider): Promise<JsonAnswer> {
  const key = j.keys[provider];
  if (!key) throw new AiError('key_refused', 'No key for this AI.');
  const model = provider === 'claude' ? j.model : j.gemini_model;
  if (!model) throw new AiError('error', 'No Gemini model.');
  const a = await ask(deps, j.institution_id, 'chance', provider, key, {
    model,
    effort: j.effort,
    system: chanceSystem(j.guidance),
    user: JSON.stringify(j.input),
    schema: CHANCE_SCHEMA as unknown as Record<string, unknown>,
    maxTokens: 4000,
  });
  if (!valid(a.data)) throw new AiError('error', 'The answer had no usable chance.');
  return a;
}

async function save(
  deps: Deps,
  j: ChanceJob,
  provider: Provider,
  a: JsonAnswer,
  counts: boolean,
  side: string | null,
) {
  await rpc(deps, 'ai_chance_save', {
    p_lead_id: j.lead_id,
    p_provider: provider,
    p_answer: a.data,
    p_model: a.model,
    p_counts: counts,
    p_side_note: side,
  });
}

const NAMES: Record<Provider, string> = { claude: 'Claude', gemini: 'Gemini' };

/** Works one claimed look. Exported for tests. */
export async function runChance(deps: Deps, j: ChanceJob): Promise<void> {
  const errors: AiError[] = [];
  if (j.mode === 'compare' && j.providers.length > 1) {
    const results = await Promise.allSettled(j.providers.map((p) => askOne(deps, j, p)));
    const ok = j.providers.map((p, i) => ({ p, r: results[i] }));
    const winner = ok.find((x) => x.p === 'claude' && x.r.status === 'fulfilled') ??
      ok.find((x) => x.r.status === 'fulfilled');
    for (const x of ok) {
      if (x.r.status === 'rejected') errors.push(toAi(x.r.reason));
    }
    if (winner) {
      const failed = ok.filter((x) => x.r.status === 'rejected').map((x) => NAMES[x.p]);
      const side = failed.length ? `${failed.join(', ')} could not answer this time.` : null;
      for (const x of ok) {
        if (x.r.status === 'fulfilled') {
          await save(deps, j, x.p, x.r.value, x === winner, x === winner ? side : null);
        }
      }
      return;
    }
  } else {
    const failed: string[] = [];
    for (const p of j.providers) {
      try {
        const a = await askOne(deps, j, p);
        const side = failed.length ? `${failed.join(', ')} could not answer this time.` : null;
        await save(deps, j, p, a, true, side);
        return;
      } catch (e) {
        errors.push(toAi(e));
        failed.push(NAMES[p]);
      }
    }
  }
  // nobody answered: a busy, resting or refused AI gives the look back; a bad answer counts as a try
  const msg = errors.map((e) => e.message).join(' · ').slice(0, 480) || 'No AI could answer.';
  if (errors.length && errors.every((e) => e.problem !== 'error')) {
    await rpc(deps, 'ai_chance_release', { p_lead_id: j.lead_id, p_error: msg });
  } else {
    await rpc(deps, 'ai_chance_fail', { p_lead_id: j.lead_id, p_error: msg, p_retry: true });
  }
}

function toAi(e: unknown): AiError {
  return e instanceof AiError ? e : new AiError('error', shortError(e));
}

export async function runChances(deps: Deps): Promise<number> {
  const jobs = (await rpc(deps, 'ai_chance_claim', { p_limit: 3 })) as ChanceJob[];
  await Promise.all(jobs.map((j) =>
    runChance(deps, j).catch(async (e) => {
      console.error('chance failed', shortError(e));
      await rpc(deps, 'ai_chance_fail', {
        p_lead_id: j.lead_id,
        p_error: shortError(e),
        p_retry: true,
      }).catch(() => {});
    })
  ));
  return jobs.length;
}
