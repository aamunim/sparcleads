import { assert, assertEquals } from 'jsr:@std/assert@1';
import { type CreditJob, runCredit, toShares } from './credit.ts';
import type { Deps } from './core.ts';

type Rpc = { name: string; body: Record<string, unknown> };

const PEOPLE = { P1: 'u-kamal', P2: 'u-dipu', P3: 'u-asha' };

const answer = {
  shares: [
    { person: 'P1', percent: 65, reason: 'Long fee talk with the father' },
    { person: 'P2', percent: 35, reason: 'Campus visit' },
  ],
  decisive: 'The fee talk',
  confidence: 'high',
};

const claudeOk = (data: unknown) =>
  new Response(
    JSON.stringify({
      id: 'msg_1',
      type: 'message',
      role: 'assistant',
      model: 'claude-sonnet-5-5',
      content: [{ type: 'text', text: JSON.stringify(data) }],
      stop_reason: 'end_turn',
      stop_sequence: null,
      usage: {
        input_tokens: 10,
        output_tokens: 5,
        cache_read_input_tokens: 0,
        cache_creation_input_tokens: 0,
      },
    }),
    { status: 200, headers: { 'content-type': 'application/json' } },
  );

function deps(ai: (url: string) => Response) {
  const rpcs: Rpc[] = [];
  const fetcher = ((input: string | URL | Request, init?: RequestInit): Promise<Response> => {
    const url = input instanceof Request ? input.url : String(input);
    if (url.includes('/rest/v1/rpc/')) {
      rpcs.push({ name: url.split('/rpc/')[1], body: JSON.parse(String(init?.body ?? '{}')) });
      return Promise.resolve(new Response('', { status: 200 }));
    }
    return Promise.resolve(ai(url));
  }) as typeof fetch;
  const d: Deps = {
    env: {
      SUPABASE_URL: 'https://db.test',
      SUPABASE_SERVICE_ROLE_KEY: 'svc',
      PUSH_SEND_SECRET: 's',
    },
    fetch: fetcher,
    now: () => 0,
    defer: () => {},
  };
  return { d, rpcs };
}

const job = (mode: CreditJob['mode'], providers: CreditJob['providers']): CreditJob => ({
  institution_id: 'i1',
  lead_id: 'l1',
  kind: 'auto',
  mode,
  providers,
  keys: { claude: 'sk-ant-api03-TESTKEYTESTKEYTESTKEY', gemini: 'AIzaTESTKEYTESTKEYTESTKEY' },
  model: 'claude-sonnet-5-5',
  effort: 'medium',
  gemini_model: 'gemini-2.5-flash',
  guidance: '',
  people: PEOPLE,
  input: { events: [] },
});

Deno.test('shares: codes become members, whole percents add up to 100', () => {
  const s = toShares({
    shares: [
      { person: 'P1', percent: 50, reason: 'a' },
      { person: 'P2', percent: 50, reason: 'b' },
      { person: 'P3', percent: 50, reason: 'c' },
      { person: 'P9', percent: 40, reason: 'not a person' },
    ],
  }, PEOPLE)!;
  assertEquals(s.map((x) => x.share).reduce((a, b) => a + b, 0), 100);
  assertEquals(s.length, 3);
  assert(s.every((x) => x.user_id.startsWith('u-')));
  assertEquals(toShares({ shares: [{ person: 'P9', percent: 100, reason: '' }] }, PEOPLE), null);
});

Deno.test('Claude answers: the shares are saved with the decisive factor', async () => {
  const { d, rpcs } = deps(() => claudeOk(answer));
  await runCredit(d, job('claude', ['claude']));
  const save = rpcs.find((r) => r.name === 'ai_credit_save')!;
  assertEquals(save.body.p_shares, [
    { user_id: 'u-kamal', share: 65, reason: 'Long fee talk with the father' },
    { user_id: 'u-dipu', share: 35, reason: 'Campus visit' },
  ]);
  assertEquals(save.body.p_decisive, 'The fee talk');
  assertEquals(save.body.p_counts, true);
  assertEquals(rpcs.find((r) => r.name === 'ai_worker_usage')?.body.p_feature, 'credit');
});

Deno.test('an answer with no usable shares counts as a try', async () => {
  const { d, rpcs } = deps(() => claudeOk({ shares: [], decisive: '', confidence: 'low' }));
  await runCredit(d, job('claude', ['claude']));
  assert(rpcs.some((r) => r.name === 'ai_credit_fail'));
  assert(!rpcs.some((r) => r.name === 'ai_credit_save'));
});
