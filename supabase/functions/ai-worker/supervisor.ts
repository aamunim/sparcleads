// The Supervisor's AI parts (spec §7.3 7.6): claims up to 3 jobs from supervisor_ai_jobs and answers each
// with the institution's AIs in order (compare counts as Claude first). Kinds: notes (read a batch of one
// person's notes), daily / weekly (reports), coach (one person), tip (today's tip for me) and ask (a
// question). The input never holds phones or e-mails; people are first names.

import { AiError, type JsonAnswer, shortError } from './ai.ts';
import { ask, type Deps, type Provider, rpc } from './core.ts';

export type SupKind = 'notes' | 'daily' | 'weekly' | 'coach' | 'tip' | 'ask';

export type SupJob = {
  id: string;
  institution_id: string;
  kind: SupKind;
  period: string | null;
  mode: 'claude' | 'gemini' | 'gemini_then_claude' | 'compare';
  providers: Provider[];
  keys: Partial<Record<Provider, string>>;
  model: string;
  effort: 'low' | 'medium' | 'high';
  gemini_model: string | null;
  input: unknown;
  refs: Record<string, string> | null;
};

const str = { type: 'string' };
const strs = { type: 'array', items: str };

export const OBJECTIONS = [
  'fee',
  'family',
  'distance',
  'time',
  'other_college',
  'job',
  'doubt',
  'documents',
  'other',
] as const;

const NOTES_SCHEMA = {
  type: 'object',
  additionalProperties: false,
  required: ['notes'],
  properties: {
    notes: {
      type: 'array',
      items: {
        type: 'object',
        additionalProperties: false,
        required: [
          'ref',
          'promise_date',
          'promise_text',
          'objections',
          'interest',
          'quality',
          'tip',
        ],
        properties: {
          ref: { type: 'string', description: 'The note ref, like n1' },
          promise_date: {
            type: 'string',
            description:
              'YYYY-MM-DD when the student or family promised to do something; empty if none',
          },
          promise_text: { type: 'string', description: 'What was promised, short; empty if none' },
          objections: { type: 'array', items: { type: 'string', enum: [...OBJECTIONS] } },
          interest: { type: 'integer', enum: [-1, 0, 1] },
          quality: { type: 'string', enum: ['good', 'thin', 'skip'] },
          tip: { type: 'string', description: 'One short tip for the caller, or empty' },
        },
      },
    },
  },
};

const REPORT_SCHEMA = {
  type: 'object',
  additionalProperties: false,
  required: ['headline', 'good', 'watch', 'people', 'next'],
  properties: {
    headline: { type: 'string', description: 'One line: the most important thing' },
    good: { ...strs, description: 'Up to 3 things that went well' },
    watch: { ...strs, description: 'Up to 3 things to watch' },
    people: {
      type: 'array',
      items: {
        type: 'object',
        additionalProperties: false,
        required: ['name', 'note'],
        properties: { name: str, note: str },
      },
    },
    next: { ...strs, description: 'Up to 3 steps for the next day or week' },
  },
};

const COACH_SCHEMA = {
  type: 'object',
  additionalProperties: false,
  required: ['headline', 'strengths', 'improve', 'say'],
  properties: {
    headline: str,
    strengths: strs,
    improve: {
      type: 'array',
      items: {
        type: 'object',
        additionalProperties: false,
        required: ['what', 'how'],
        properties: { what: str, how: str },
      },
    },
    say: { type: 'string', description: 'How the manager can open the talk, kindly' },
  },
};

const TIP_SCHEMA = {
  type: 'object',
  additionalProperties: false,
  required: ['tip', 'why'],
  properties: { tip: str, why: str },
};

const ASK_SCHEMA = {
  type: 'object',
  additionalProperties: false,
  required: ['answer', 'points'],
  properties: { answer: str, points: strs },
};

const SCHEMAS: Record<SupKind, Record<string, unknown>> = {
  notes: NOTES_SCHEMA,
  daily: REPORT_SCHEMA,
  weekly: REPORT_SCHEMA,
  coach: COACH_SCHEMA,
  tip: TIP_SCHEMA,
  ask: ASK_SCHEMA,
};

const BASE = [
  'You are the admission supervisor of a college in Bangladesh. Staff call students and families about',
  'admission. Use only the numbers and notes given. Never invent facts, names or numbers. People are',
  'named by first name only. Write in simple, kind Bangla (names and numbers as given). Keep every line',
  'short; a manager reads it on a phone.',
];

export function supSystem(kind: SupKind): string {
  const parts: Record<SupKind, string[]> = {
    notes: [
      'Read each call or lead note (they may be in Bangla, English or Banglish) and fill one item per ref:',
      '- promise_date: if the student or family promised something on a day ("will come Sunday", "kal',
      '  janabe"), the date as YYYY-MM-DD, counted from "today"/"weekday" in the input; else "".',
      '- promise_text: what was promised, a few words; "" when no promise.',
      '- objections: why they hesitate, from the list only (fee, family, distance, time, other_college,',
      '  job, doubt, documents, other); [] when none.',
      '- interest: 1 warmer, -1 cooler, 0 unclear or the same.',
      '- quality: good (says what happened and what is next), thin (too short to help the next caller,',
      '  like "called" or "ok"), skip (not about the student, like a test).',
      '- tip: one short Bangla tip for the caller when it would help, else "".',
    ],
    daily: [
      "Write today's report for the manager from the numbers: a headline, up to 3 good things, up to 3",
      'things to watch, one short line for people who stand out (good or worrying), and up to 3 next steps.',
    ],
    weekly: [
      "Write this week's report for the admins from the numbers: a headline, up to 3 good things, up to 3",
      'things to watch, one short line per person who stands out, and up to 3 steps for next week.',
    ],
    coach: [
      'Help a manager coach one person ("person") for a one-to-one talk, using the last 14 days of their',
      "numbers next to the team's. Give a headline, 2-3 strengths, up to 3 things to improve with how,",
      'and one kind sentence to open the talk. Never shame; be specific.',
    ],
    tip: [
      'Give this person one practical tip for today from their last 7 days, and why in one line.',
    ],
    ask: [
      'Answer the question from "numbers" (the last 30 days of what the asker may see). If the numbers do',
      'not answer it, say so plainly. Give a short answer and up to 4 points.',
    ],
  };
  return [...BASE, '', ...parts[kind]].join('\n');
}

/** A usable answer for this kind, or null. Exported for tests. */
export function cleanAnswer(kind: SupKind, data: unknown): Record<string, unknown> | null {
  if (!data || typeof data !== 'object') return null;
  const d = data as Record<string, unknown>;
  const s = (v: unknown, n = 500) => (typeof v === 'string' ? v.trim().slice(0, n) : '');
  const list = (v: unknown, n = 5) =>
    Array.isArray(v) ? v.map((x) => s(x, 300)).filter(Boolean).slice(0, n) : [];
  switch (kind) {
    case 'notes': {
      if (!Array.isArray(d.notes)) return null;
      const notes = d.notes.filter((x) => x && typeof x === 'object' && typeof x.ref === 'string');
      if (!notes.length) return null;
      return { notes };
    }
    case 'daily':
    case 'weekly': {
      const headline = s(d.headline, 300);
      if (!headline) return null;
      const people = Array.isArray(d.people)
        ? d.people.map((p) => ({ name: s(p?.name, 60), note: s(p?.note, 300) }))
          .filter((p) => p.name && p.note).slice(0, 12)
        : [];
      return { headline, good: list(d.good), watch: list(d.watch), people, next: list(d.next) };
    }
    case 'coach': {
      const headline = s(d.headline, 300);
      if (!headline) return null;
      const improve = Array.isArray(d.improve)
        ? d.improve.map((p) => ({ what: s(p?.what, 200), how: s(p?.how, 400) }))
          .filter((p) => p.what).slice(0, 4)
        : [];
      return { headline, strengths: list(d.strengths, 4), improve, say: s(d.say, 400) };
    }
    case 'tip': {
      const tip = s(d.tip, 400);
      return tip ? { tip, why: s(d.why, 300) } : null;
    }
    case 'ask': {
      const answer = s(d.answer, 1500);
      return answer ? { answer, points: list(d.points, 6) } : null;
    }
  }
}

const TOKENS: Record<SupKind, number> = {
  notes: 6000,
  daily: 3000,
  weekly: 3000,
  coach: 2500,
  tip: 800,
  ask: 2500,
};

async function askOne(
  deps: Deps,
  j: SupJob,
  provider: Provider,
): Promise<{ a: JsonAnswer; data: Record<string, unknown> }> {
  const key = j.keys[provider];
  if (!key) throw new AiError('key_refused', 'No key for this AI.');
  const model = provider === 'claude' ? j.model : j.gemini_model;
  if (!model) throw new AiError('error', 'No Gemini model.');
  const a = await ask(deps, j.institution_id, 'supervisor', provider, key, {
    model,
    effort: j.kind === 'notes' || j.kind === 'tip' ? 'low' : j.effort,
    system: supSystem(j.kind),
    user: JSON.stringify(j.input),
    schema: SCHEMAS[j.kind],
    maxTokens: TOKENS[j.kind],
  });
  const data = cleanAnswer(j.kind, a.data);
  if (!data) throw new AiError('error', 'The answer was empty.');
  return { a, data };
}

function toAi(e: unknown): AiError {
  return e instanceof AiError ? e : new AiError('error', shortError(e));
}

/** Works one claimed job. Exported for tests. */
export async function runSupJob(deps: Deps, j: SupJob): Promise<void> {
  const order = j.mode === 'compare'
    ? [...j.providers].sort((a, b) => (a === 'claude' ? -1 : b === 'claude' ? 1 : 0))
    : j.providers;
  const errors: AiError[] = [];
  for (const p of order) {
    try {
      const x = await askOne(deps, j, p);
      await rpc(deps, 'sup_ai_save', {
        p_job_id: j.id,
        p_provider: p,
        p_answer: x.data,
        p_model: x.a.model,
        p_refs: j.kind === 'notes' ? j.refs ?? {} : null,
      });
      return;
    } catch (e) {
      errors.push(toAi(e));
    }
  }
  const msg = errors.map((e) => e.message).join(' · ').slice(0, 480) || 'No AI could answer.';
  if (errors.length && errors.every((e) => e.problem !== 'error')) {
    await rpc(deps, 'sup_ai_release', { p_job_id: j.id, p_error: msg });
  } else {
    await rpc(deps, 'sup_ai_fail', { p_job_id: j.id, p_error: msg, p_retry: true });
  }
}

export async function runSupervisor(deps: Deps): Promise<number> {
  const jobs = (await rpc(deps, 'sup_ai_claim', { p_limit: 3 })) as SupJob[];
  await Promise.all(jobs.map((j) =>
    runSupJob(deps, j).catch(async (e) => {
      console.error('supervisor job failed', shortError(e));
      await rpc(deps, 'sup_ai_fail', { p_job_id: j.id, p_error: shortError(e), p_retry: true })
        .catch(() => {});
    })
  ));
  return jobs.length;
}
