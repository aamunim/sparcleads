import { assert, assertEquals } from 'jsr:@std/assert@1';
import { type ChanceJob, chanceSystem, runChance } from './chance.ts';
import type { Deps } from './core.ts';

type Rpc = { name: string; body: Record<string, unknown> };

const ANSWER = {
  chance: 70,
  summary: 'Keen',
  good: [],
  risks: [],
  objections: [],
  actions: [],
  script: [],
  best_time: 'Evening',
  next_call_days: 1,
  next_call_why: 'Soon',
};

const claudeOk = (chance: number) =>
  new Response(
    JSON.stringify({
      id: 'msg_1',
      type: 'message',
      role: 'assistant',
      model: 'claude-sonnet-5-5',
      content: [{ type: 'text', text: JSON.stringify({ ...ANSWER, chance }) }],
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

const geminiOk = (chance: number) =>
  new Response(
    JSON.stringify({
      candidates: [{
        content: { parts: [{ text: JSON.stringify({ ...ANSWER, chance }) }] },
        finishReason: 'STOP',
      }],
      usageMetadata: { promptTokenCount: 10, candidatesTokenCount: 5 },
    }),
    { status: 200 },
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

const job = (mode: ChanceJob['mode'], providers: ChanceJob['providers']): ChanceJob => ({
  institution_id: 'i1',
  lead_id: 'l1',
  kind: 'check',
  mode,
  providers,
  keys: { claude: 'sk-ant-api03-TESTKEYTESTKEYTESTKEY', gemini: 'AIzaTESTKEYTESTKEYTESTKEY' },
  model: 'claude-sonnet-5-5',
  effort: 'medium',
  gemini_model: 'gemini-2.5-flash',
  guidance: 'We have a hostel.',
  input: { events: [] },
});

Deno.test('compare: both answer, Claude counts', async () => {
  const { d, rpcs } = deps((u) => u.includes('anthropic') ? claudeOk(70) : geminiOk(40));
  await runChance(d, job('compare', ['claude', 'gemini']));
  const saves = rpcs.filter((r) => r.name === 'ai_chance_save');
  assertEquals(saves.length, 2);
  assertEquals(saves.find((s) => s.body.p_counts)?.body.p_provider, 'claude');
  assertEquals(rpcs.filter((r) => r.name === 'ai_worker_usage').length, 2);
});

Deno.test('gemini then Claude: Claude answers when Gemini is out of quota, with a side note', async () => {
  const { d, rpcs } = deps((u) =>
    u.includes('anthropic')
      ? claudeOk(55)
      : new Response('{"error": {"status": "RESOURCE_EXHAUSTED"}}', { status: 429 })
  );
  await runChance(d, job('gemini_then_claude', ['gemini', 'claude']));
  const save = rpcs.find((r) => r.name === 'ai_chance_save')!;
  assertEquals(save.body.p_provider, 'claude');
  assertEquals(save.body.p_side_note, 'Gemini could not answer this time.');
  const problem = rpcs.find((r) => r.name === 'ai_worker_problem')!;
  assertEquals(problem.body.p_problem, 'quota');
  assertEquals(problem.body.p_pause_minutes, 15);
});

Deno.test('a busy AI gives the look back; a bad answer counts as a try', async () => {
  const busy = deps(() => new Response('{"error": {"status": "UNAVAILABLE"}}', { status: 503 }));
  await runChance(busy.d, job('gemini', ['gemini']));
  assert(busy.rpcs.some((r) => r.name === 'ai_chance_release'));
  const bad = deps(() =>
    new Response(
      JSON.stringify({ candidates: [{ content: { parts: [{ text: '{"chance": 400}' }] } }] }),
      { status: 200 },
    )
  );
  await runChance(bad.d, job('gemini', ['gemini']));
  assert(bad.rpcs.some((r) => r.name === 'ai_chance_fail'));
});

Deno.test('the college guidance is part of the cached system prompt', () => {
  assert(chanceSystem('We have a hostel.').includes('We have a hostel.'));
  assert(!chanceSystem('').includes('What the college says'));
});
