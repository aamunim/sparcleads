import { assert, assertEquals } from 'jsr:@std/assert@1';
import { type ChatJob, cleanAnswer, runChat } from './chat.ts';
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

const job = (over: Partial<ChatJob> = {}): ChatJob => ({
  id: 'm1',
  institution_id: 'i1',
  chat_id: 'c1',
  mode: 'claude',
  providers: ['claude'],
  keys: { claude: 'sk-ant-api03-TESTKEYTESTKEYTESTKEY' },
  model: 'claude-sonnet-5-5',
  effort: 'medium',
  gemini_model: null,
  context: { history: [{ role: 'user', text: 'রহিমের কী অবস্থা?' }], people: [] },
  ...over,
});

const answer = {
  answer: 'রহিমকে কাল ফোন করুন।',
  links: [{ type: 'lead', id: 'l1', name: 'Rahim' }],
  actions: [{
    type: 'follow_up',
    lead_id: 'l1',
    lead_ids: [],
    to: '',
    due_at: '2026-12-07 10:00',
    note: 'ফি',
    text: '',
  }],
  memory: 'রহিমের ফি নিয়ে কথা',
};

Deno.test('the chat reads what the AI asked for, then saves the answer', async () => {
  const replies = [
    { reads: [{ kind: 'lead', query: 'Rahim' }, { kind: 'made_up', query: '' }] },
    answer,
  ];
  const { d, rpcs } = deps(() => claudeOk(replies.shift()));
  await runChat(d, job());
  const read = rpcs.find((r) => r.name === 'sup_chat_read')!;
  assertEquals(read.body.p_reads, [{ kind: 'lead', query: 'Rahim' }]);
  const save = rpcs.find((r) => r.name === 'sup_chat_save')!;
  assertEquals(save.body.p_sources, ['lead']);
  assertEquals((save.body.p_answer as { actions: unknown[] }).actions, [
    { type: 'follow_up', lead_id: 'l1', due_at: '2026-12-07 10:00', note: 'ফি' },
  ]);
  assertEquals(rpcs.find((r) => r.name === 'ai_worker_usage')?.body.p_feature, 'supervisor_chat');
});

Deno.test('no reads for small talk; an empty answer counts as a try', async () => {
  const replies = [{ reads: [] }, { answer: ' ', links: [], actions: [], memory: '' }];
  const { d, rpcs } = deps(() => claudeOk(replies.shift()));
  await runChat(d, job());
  assert(!rpcs.some((r) => r.name === 'sup_chat_read'));
  assert(rpcs.some((r) => r.name === 'sup_chat_fail'));
});

Deno.test('a refused key lets the reply wait', async () => {
  const { d, rpcs } = deps(() =>
    new Response(JSON.stringify({ type: 'error', error: { type: 'authentication_error' } }), {
      status: 401,
      headers: { 'content-type': 'application/json' },
    })
  );
  await runChat(d, job());
  assert(rpcs.some((r) => r.name === 'sup_chat_release'));
});

Deno.test('clean answer keeps only filled action fields', () => {
  assertEquals(cleanAnswer({ answer: '' }), null);
  const a = cleanAnswer({
    ...answer,
    actions: [{ type: 'message', to: 'u1', text: 'hi', lead_id: '', lead_ids: [] }],
  })!;
  assertEquals(a.actions, [{ type: 'message', to: 'u1', text: 'hi' }]);
});
