import { assert, assertEquals, assertRejects } from 'jsr:@std/assert@1';
import { AiError } from './ai.ts';
import { claudeJson, claudeTest } from './claude.ts';
import { geminiJson, geminiTest, pickFlash } from './gemini.ts';
import { type Deps, handle, work } from './handler.ts';

type Call = { url: string; body: string; headers: Headers };

function fake(routes: (url: string, body: string) => Response | undefined) {
  const calls: Call[] = [];
  const fetcher = ((input: string | URL | Request, init?: RequestInit): Promise<Response> => {
    const url = input instanceof Request ? input.url : String(input);
    const body = typeof init?.body === 'string' ? init.body : '';
    calls.push({
      url,
      body,
      headers: new Headers(init?.headers ?? (input instanceof Request ? input.headers : undefined)),
    });
    const res = routes(url, body);
    return Promise.resolve(res ?? new Response('not found', { status: 404 }));
  }) as typeof fetch;
  return { calls, fetcher };
}

const json = (v: unknown, status = 200) =>
  new Response(JSON.stringify(v), { status, headers: { 'content-type': 'application/json' } });

const KEY = 'sk-ant-api03-TESTKEYTESTKEYTESTKEY';

Deno.test('claudeTest lists models with the key, and a refused key is key_refused', async () => {
  const ok = fake((u) =>
    u.includes('/v1/models')
      ? json({ data: [], has_more: false, first_id: null, last_id: null })
      : undefined
  );
  await claudeTest(KEY, ok.fetcher);
  assertEquals(ok.calls[0].headers.get('authorization'), `Bearer ${KEY}`);
  const bad = fake(() =>
    json(
      { type: 'error', error: { type: 'authentication_error', message: 'invalid x-api-key' } },
      401,
    )
  );
  const e = await assertRejects(() => claudeTest(KEY, bad.fetcher), AiError);
  assertEquals(e.problem, 'key_refused');
  assert(!e.message.includes('TESTKEY'));
});

Deno.test('claudeJson caches the system prompt, asks for JSON and returns the usage', async () => {
  const f = fake((u) =>
    u.endsWith('/v1/messages')
      ? json({
        id: 'msg_1',
        type: 'message',
        role: 'assistant',
        model: 'claude-sonnet-5-5',
        content: [{ type: 'text', text: '{"chance": 64}' }],
        stop_reason: 'end_turn',
        stop_sequence: null,
        usage: {
          input_tokens: 120,
          output_tokens: 30,
          cache_read_input_tokens: 900,
          cache_creation_input_tokens: 0,
        },
      })
      : undefined
  );
  const a = await claudeJson(KEY, f.fetcher, {
    model: 'claude-sonnet-5-5',
    system: 'rules',
    user: 'story',
    schema: {
      type: 'object',
      properties: { chance: { type: 'integer' } },
      required: ['chance'],
      additionalProperties: false,
    },
  });
  assertEquals(a.data, { chance: 64 });
  assertEquals(a.usage, { in: 120, out: 30, cacheRead: 900, cacheWrite: 0 });
  const sent = JSON.parse(f.calls[0].body);
  assertEquals(sent.system[0].cache_control, { type: 'ephemeral' });
  assertEquals(sent.output_config.format.type, 'json_schema');
  assertEquals(sent.output_config.effort, 'medium');
});

Deno.test('Claude: out of credit and overloaded map to their problems', async () => {
  const credit = fake(() =>
    json({ type: 'error', error: { type: 'billing_error', message: 'no credit' } }, 402)
  );
  const ask = { model: 'claude-haiku-5-5', system: 's', user: 'u', schema: { type: 'object' } };
  assertEquals(
    (await assertRejects(() => claudeJson(KEY, credit.fetcher, ask), AiError)).problem,
    'no_credit',
  );
  const busy = fake(() =>
    json({ type: 'error', error: { type: 'overloaded_error', message: 'busy' } }, 529)
  );
  assertEquals(
    (await assertRejects(() => claudeJson(KEY, busy.fetcher, ask), AiError)).problem,
    'busy',
  );
});

Deno.test('pickFlash keeps 2.5+ Flash models, best first, no lite or preview', () => {
  const m = (name: string) => ({
    name: `models/${name}`,
    supportedGenerationMethods: ['generateContent'],
  });
  assertEquals(
    pickFlash([
      m('gemini-1.5-flash'),
      m('gemini-2.5-flash'),
      m('gemini-2.5-flash-lite'),
      m('gemini-3.0-flash-preview'),
      m('gemini-3.0-flash'),
      m('gemini-2.0-flash'),
      m('gemini-2.5-pro'),
    ]),
    ['gemini-3.0-flash', 'gemini-2.5-flash'],
  );
});

Deno.test('Gemini: test lists models; quota rests 15 minutes; JSON answer with usage', async () => {
  const f = fake((u) =>
    u.includes('/models?')
      ? json({
        models: [{
          name: 'models/gemini-2.5-flash',
          supportedGenerationMethods: ['generateContent'],
        }],
      })
      : undefined
  );
  assertEquals(await geminiTest('AIzaTEST', f.fetcher), ['gemini-2.5-flash']);
  assertEquals(f.calls[0].headers.get('x-goog-api-key'), 'AIzaTEST');
  const q = fake(() => json({ error: { code: 429, status: 'RESOURCE_EXHAUSTED' } }, 429));
  const e = await assertRejects(() => geminiTest('AIzaTEST', q.fetcher), AiError);
  assertEquals([e.problem, e.pauseMinutes], ['quota', 15]);
  const g = fake(() =>
    json({
      candidates: [{ content: { parts: [{ text: '{"chance": 20}' }] }, finishReason: 'STOP' }],
      usageMetadata: { promptTokenCount: 50, candidatesTokenCount: 8 },
    })
  );
  const a = await geminiJson('AIzaTEST', g.fetcher, {
    model: 'gemini-2.5-flash',
    system: 's',
    user: 'u',
    schema: { type: 'object' },
  });
  assertEquals([a.data, a.usage.in, a.usage.out], [{ chance: 20 }, 50, 8]);
  assertEquals(JSON.parse(g.calls[0].body).generationConfig.responseMimeType, 'application/json');
});

function deps(fetcher: typeof fetch, deferred: Promise<unknown>[]): Deps {
  let t = 0;
  return {
    env: {
      SUPABASE_URL: 'https://db.test',
      SUPABASE_SERVICE_ROLE_KEY: 'svc',
      PUSH_SEND_SECRET: 'sekret',
    },
    fetch: fetcher,
    now: () => (t += 10),
    defer: (p) => deferred.push(p),
  };
}

Deno.test('handle refuses a wrong secret and answers at once with the work deferred', async () => {
  const f = fake(() => json([]));
  const deferred: Promise<unknown>[] = [];
  const d = deps(f.fetcher, deferred);
  assertEquals(
    handle(
      new Request('https://x/ai-worker', { method: 'POST', headers: { 'x-ai-secret': 'nope' } }),
      d,
    ).status,
    401,
  );
  const res = handle(
    new Request('https://x/ai-worker', { method: 'POST', headers: { 'x-ai-secret': 'sekret' } }),
    d,
  );
  assertEquals(res.status, 202);
  await Promise.all(deferred);
  assert(f.calls.some((c) => c.url.endsWith('/rpc/ai_worker_tests_claim')));
});

Deno.test('work tests each claimed key and reports the result (Gemini with its models)', async () => {
  let claimed = false;
  const f = fake((u) => {
    if (u.endsWith('/rpc/ai_worker_tests_claim')) {
      if (claimed) return json([]);
      claimed = true;
      return json([
        { institution_id: 'i1', provider: 'claude', key: KEY },
        { institution_id: 'i1', provider: 'gemini', key: 'AIzaTEST' },
      ]);
    }
    if (u.includes('api.anthropic.com')) {
      return json({ type: 'error', error: { type: 'authentication_error', message: 'bad' } }, 401);
    }
    if (u.includes('generativelanguage')) {
      return json({
        models: [{
          name: 'models/gemini-2.5-flash',
          supportedGenerationMethods: ['generateContent'],
        }],
      });
    }
    if (u.endsWith('/rpc/ai_worker_test_done')) return new Response('', { status: 200 });
    return undefined;
  });
  assertEquals(await work(deps(f.fetcher, [])), 2);
  const done = f.calls.filter((c) => c.url.endsWith('/rpc/ai_worker_test_done')).map((c) =>
    JSON.parse(c.body)
  );
  const claude = done.find((d) => d.p_provider === 'claude');
  const gemini = done.find((d) => d.p_provider === 'gemini');
  assertEquals([claude.p_ok, claude.p_problem], [false, 'key_refused']);
  assertEquals([gemini.p_ok, gemini.p_models], [true, ['gemini-2.5-flash']]);
});
