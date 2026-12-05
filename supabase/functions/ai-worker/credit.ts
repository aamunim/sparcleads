// AI admission credit (spec §7.1 6.3, §7.2): claims up to 3 admissions, asks the AI(s) of the institution's
// mode how to split the credit between the people who worked on the lead, and saves each answer. People
// are codes (P1, P2…) in the story; the claim maps them back to members. Shares are made whole percents
// adding up to 100. Same order of AIs as the lead chance: compare (Claude counts), or one after another.

import { AiError, type JsonAnswer, shortError } from './ai.ts';
import { ask, type Deps, type Provider, rpc } from './core.ts';

export type CreditJob = {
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
  people: Record<string, string>;
  input: unknown;
};

export type Share = { user_id: string; share: number; reason: string };

const str = { type: 'string' };

export const CREDIT_SCHEMA = {
  type: 'object',
  additionalProperties: false,
  required: ['shares', 'decisive', 'confidence'],
  properties: {
    shares: {
      type: 'array',
      items: {
        type: 'object',
        additionalProperties: false,
        required: ['person', 'percent', 'reason'],
        properties: {
          person: { type: 'string', description: 'A person code from the story, like P1' },
          percent: { type: 'integer', description: 'Whole percent; all shares add up to 100' },
          reason: str,
        },
      },
    },
    decisive: { type: 'string', description: 'The one thing that most made this admission happen' },
    confidence: { type: 'string', enum: ['high', 'medium', 'low'] },
  },
} as const;

export function creditSystem(guidance: string): string {
  return [
    'You help a college in Bangladesh give fair credit for an admission. From the story of one student',
    '(from first contact to a day after the admission), split the credit between the people who worked on',
    'it, in whole percents adding up to 100, with a short reason for each.',
    '',
    'Rules:',
    '- Use only what the story shows. People are codes (P1, P2…); give shares only to codes in "people".',
    '- Weigh what moved the student: talks that answered doubts, a campus visit, fee talks, follow-ups after',
    '  silence, bringing the lead. Pressing Admitted or taking the payment alone is paperwork, worth little.',
    '- Many unanswered calls are effort but count less than one good talk.',
    '- Leave out people whose part made no difference (a share must be at least 1%).',
    '- decisive: one short sentence on what most made the admission happen.',
    '- confidence: high when the story is clear, low when it is thin or mixed.',
    '- reasons: short, plain English. Never invent facts.',
    ...(guidance.trim() ? ['', 'What the college says about itself:', guidance.trim()] : []),
  ].join('\n');
}

/** The answer's shares as members with whole percents adding up to 100, or null when nothing is usable. */
export function toShares(data: unknown, people: Record<string, string>): Share[] | null {
  const d = data as { shares?: { person?: unknown; percent?: unknown; reason?: unknown }[] };
  if (!Array.isArray(d?.shares)) return null;
  const byUser = new Map<string, { share: number; reason: string }>();
  for (const s of d.shares) {
    const user = typeof s?.person === 'string' ? people[s.person.trim()] : undefined;
    const pct = typeof s?.percent === 'number' && Number.isFinite(s.percent) ? s.percent : 0;
    if (!user || pct <= 0) continue;
    const reason = typeof s.reason === 'string' ? s.reason.slice(0, 300) : '';
    const had = byUser.get(user);
    byUser.set(user, {
      share: (had?.share ?? 0) + pct,
      reason: had ? `${had.reason}; ${reason}`.slice(0, 300) : reason,
    });
  }
  const total = [...byUser.values()].reduce((a, s) => a + s.share, 0);
  if (total <= 0) return null;
  // scale to 100 by largest remainder, then drop anyone left at 0
  const raw = [...byUser.entries()].map(([user_id, s]) => ({
    user_id,
    reason: s.reason,
    exact: (s.share * 100) / total,
  }));
  const out = raw.map((r) => ({ ...r, share: Math.floor(r.exact) }));
  let left = 100 - out.reduce((a, s) => a + s.share, 0);
  const order = [...out].sort((a, b) => (b.exact - b.share) - (a.exact - a.share));
  for (const r of order) {
    if (left <= 0) break;
    r.share += 1;
    left -= 1;
  }
  const kept = out.filter((s) => s.share > 0);
  if (!kept.length) return null;
  return kept.sort((a, b) => b.share - a.share).map(({ user_id, share, reason }) => ({
    user_id,
    share,
    reason,
  }));
}

type Answer = { a: JsonAnswer; shares: Share[] };

async function askOne(deps: Deps, j: CreditJob, provider: Provider): Promise<Answer> {
  const key = j.keys[provider];
  if (!key) throw new AiError('key_refused', 'No key for this AI.');
  const model = provider === 'claude' ? j.model : j.gemini_model;
  if (!model) throw new AiError('error', 'No Gemini model.');
  const a = await ask(deps, j.institution_id, 'credit', provider, key, {
    model,
    effort: j.effort,
    system: creditSystem(j.guidance),
    user: JSON.stringify(j.input),
    schema: CREDIT_SCHEMA as unknown as Record<string, unknown>,
    maxTokens: 2000,
  });
  const shares = toShares(a.data, j.people);
  if (!shares) throw new AiError('error', 'The answer had no usable shares.');
  return { a, shares };
}

async function save(
  deps: Deps,
  j: CreditJob,
  provider: Provider,
  x: Answer,
  counts: boolean,
  side: string | null,
) {
  const d = x.a.data as { decisive?: unknown; confidence?: unknown };
  await rpc(deps, 'ai_credit_save', {
    p_lead_id: j.lead_id,
    p_provider: provider,
    p_shares: x.shares,
    p_decisive: typeof d.decisive === 'string' ? d.decisive.slice(0, 500) : null,
    p_confidence: typeof d.confidence === 'string' ? d.confidence : 'medium',
    p_model: x.a.model,
    p_counts: counts,
    p_side_note: side,
  });
}

const NAMES: Record<Provider, string> = { claude: 'Claude', gemini: 'Gemini' };

function toAi(e: unknown): AiError {
  return e instanceof AiError ? e : new AiError('error', shortError(e));
}

/** Works one claimed admission. Exported for tests. */
export async function runCredit(deps: Deps, j: CreditJob): Promise<void> {
  const errors: AiError[] = [];
  if (j.mode === 'compare' && j.providers.length > 1) {
    const results = await Promise.allSettled(j.providers.map((p) => askOne(deps, j, p)));
    const all = j.providers.map((p, i) => ({ p, r: results[i] }));
    const winner = all.find((x) => x.p === 'claude' && x.r.status === 'fulfilled') ??
      all.find((x) => x.r.status === 'fulfilled');
    for (const x of all) {
      if (x.r.status === 'rejected') errors.push(toAi(x.r.reason));
    }
    if (winner) {
      const failed = all.filter((x) => x.r.status === 'rejected').map((x) => NAMES[x.p]);
      const side = failed.length ? `${failed.join(', ')} could not answer this time.` : null;
      for (const x of all) {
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
        const x = await askOne(deps, j, p);
        const side = failed.length ? `${failed.join(', ')} could not answer this time.` : null;
        await save(deps, j, p, x, true, side);
        return;
      } catch (e) {
        errors.push(toAi(e));
        failed.push(NAMES[p]);
      }
    }
  }
  const msg = errors.map((e) => e.message).join(' · ').slice(0, 480) || 'No AI could answer.';
  if (errors.length && errors.every((e) => e.problem !== 'error')) {
    await rpc(deps, 'ai_credit_release', { p_lead_id: j.lead_id, p_error: msg });
  } else {
    await rpc(deps, 'ai_credit_fail', { p_lead_id: j.lead_id, p_error: msg, p_retry: true });
  }
}

export async function runCredits(deps: Deps): Promise<number> {
  const jobs = (await rpc(deps, 'ai_credit_claim', { p_limit: 3 })) as CreditJob[];
  await Promise.all(jobs.map((j) =>
    runCredit(deps, j).catch(async (e) => {
      console.error('credit failed', shortError(e));
      await rpc(deps, 'ai_credit_fail', {
        p_lead_id: j.lead_id,
        p_error: shortError(e),
        p_retry: true,
      }).catch(() => {});
    })
  ));
  return jobs.length;
}
