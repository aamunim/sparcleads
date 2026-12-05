import { assert, assertEquals } from 'jsr:@std/assert@1';
import { cleanAnswer, runSupJob, type SupJob } from './supervisor.ts';
import type { Deps } from './core.ts';

type Rpc = { name: string; body: Record<string, unknown> };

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

const job = (kind: SupJob['kind'], over: Partial<SupJob> = {}): SupJob => ({
  id: 'j1',
  institution_id: 'i1',
  kind,
  period: '2026-12-05',
  mode: 'claude',
  providers: ['claude'],
  keys: { claude: 'sk-ant-api03-TESTKEYTESTKEYTESTKEY', gemini: 'AIzaTESTKEYTESTKEYTESTKEY' },
  model: 'claude-sonnet-5-5',
  effort: 'medium',
  gemini_model: 'gemini-2.5-flash',
  input: { notes: [] },
  refs: kind === 'notes' ? { n1: 'h1' } : null,
  ...over,
});

const note = {
  ref: 'n1',
  promise_date: '2026-12-07',
  promise_text: 'রবিবার আসবে',
  objections: ['fee'],
  interest: 1,
  quality: 'good',
  tip: '',
};

Deno.test('notes: the answer is saved with the refs', async () => {
  const { d, rpcs } = deps(() => claudeOk({ notes: [note] }));
  await runSupJob(d, job('notes'));
  const save = rpcs.find((r) => r.name === 'sup_ai_save')!;
  assertEquals(save.body.p_refs, { n1: 'h1' });
  assertEquals((save.body.p_answer as { notes: unknown[] }).notes.length, 1);
  assertEquals(rpcs.find((r) => r.name === 'ai_worker_usage')?.body.p_feature, 'supervisor');
});

Deno.test('a report without a headline counts as a try', async () => {
  const { d, rpcs } = deps(() =>
    claudeOk({ headline: '', good: [], watch: [], people: [], next: [] })
  );
  await runSupJob(d, job('daily'));
  assert(rpcs.some((r) => r.name === 'sup_ai_fail'));
  assert(!rpcs.some((r) => r.name === 'sup_ai_save'));
});

Deno.test('compare asks Claude first; a refused key lets the job wait', async () => {
  const urls: string[] = [];
  const { d, rpcs } = deps((url) => {
    urls.push(url);
    return new Response(
      JSON.stringify({ type: 'error', error: { type: 'authentication_error' } }),
      {
        status: 401,
        headers: { 'content-type': 'application/json' },
      },
    );
  });
  await runSupJob(
    d,
    job('tip', { mode: 'compare', providers: ['gemini', 'claude'], keys: { claude: 'k' } }),
  );
  assert(urls[0].includes('anthropic'));
  assert(rpcs.some((r) => r.name === 'sup_ai_release'));
});

Deno.test('answers are trimmed to the shape the app reads', () => {
  const r = cleanAnswer('daily', {
    headline: ' ভালো দিন ',
    good: ['a', 1, ''],
    watch: [],
    people: [{ name: 'Kamal', note: 'বেশি কল' }, { name: '', note: 'x' }],
    next: ['b'],
  })!;
  assertEquals(r.headline, 'ভালো দিন');
  assertEquals(r.good, ['a']);
  assertEquals((r.people as unknown[]).length, 1);
  assertEquals(cleanAnswer('ask', { answer: '', points: [] }), null);
  assertEquals(
    cleanAnswer('tip', { tip: 'আগে নতুন লিডে কল করুন', why: '' })?.tip,
    'আগে নতুন লিডে কল করুন',
  );
});
