import { assert, assertEquals } from 'jsr:@std/assert@1';
import type { Deps } from './core.ts';
import { cleanDrafts, cleanPlan, maxLetters, runSms, type SmsJob } from './sms.ts';

const job: SmsJob = {
  id: 'j1',
  institution_id: 'i1',
  providers: ['claude'],
  keys: { claude: 'sk-ant-api03-TESTKEYTESTKEYTESTKEY' },
  model: 'claude-sonnet-5-5',
  gemini_model: null,
  ask: {
    goal: 'Open day on Friday',
    hint: '',
    tone: 'friendly',
    language: 'bn',
    parts: 2,
    draft: '',
    group: 'active',
    audience: 40,
    filter_label: '',
    institution: 'Test One',
    courses: ['B.Ed'],
  },
};

function deps(answer: Response) {
  const saved: Record<string, unknown>[] = [];
  let prompt = '';
  const d: Deps = {
    env: { SUPABASE_URL: 'https://db.test', SUPABASE_SERVICE_ROLE_KEY: 'svc' },
    fetch: ((input: string | URL | Request, init?: RequestInit) => {
      const url = input instanceof Request ? input.url : String(input);
      if (url.includes('/rest/v1/rpc/')) {
        if (url.endsWith('_save')) saved.push(JSON.parse(String(init?.body)));
        return Promise.resolve(new Response('', { status: 200 }));
      }
      prompt = String(init?.body ?? '');
      return Promise.resolve(answer);
    }) as typeof fetch,
    now: () => 0,
    defer: () => {},
  };
  return { d, saved, prompt: () => prompt };
}

Deno.test('drafts are saved, and the AI is told how long they may be', async () => {
  const f = deps(Response.json({
    id: 'm',
    type: 'message',
    role: 'assistant',
    model: 'claude-sonnet-5-5',
    content: [{ type: 'text', text: '{"drafts": ["এক", " এক ", "দুই"]}' }],
    stop_reason: 'end_turn',
    stop_sequence: null,
    usage: {
      input_tokens: 1,
      output_tokens: 1,
      cache_read_input_tokens: 0,
      cache_creation_input_tokens: 0,
    },
  }));
  await runSms(f.d, job);
  assertEquals(f.saved[0].p_drafts, ['এক', 'দুই']);
  assert(f.prompt().includes('max_letters\\":134'));
});

Deno.test('an answer cut short: its tokens are written down, and thinking has room of its own', async () => {
  const used: Record<string, unknown>[] = [];
  let sent: Record<string, unknown> = {};
  const d: Deps = {
    env: { SUPABASE_URL: 'https://db.test', SUPABASE_SERVICE_ROLE_KEY: 'svc' },
    fetch: ((input: string | URL | Request, init?: RequestInit) => {
      const url = input instanceof Request ? input.url : String(input);
      if (url.includes('/rest/v1/rpc/')) {
        if (url.endsWith('ai_worker_usage')) used.push(JSON.parse(String(init?.body)));
        return Promise.resolve(new Response('', { status: 200 }));
      }
      sent = JSON.parse(String(init?.body));
      return Promise.resolve(Response.json({
        candidates: [{ content: { parts: [{ text: '{"dra' }] }, finishReason: 'MAX_TOKENS' }],
        usageMetadata: { promptTokenCount: 10, candidatesTokenCount: 5, thoughtsTokenCount: 700 },
      }));
    }) as typeof fetch,
    now: () => 0,
    defer: () => {},
  };
  await runSms(d, {
    ...job,
    providers: ['gemini'],
    keys: { gemini: 'k' },
    gemini_model: 'gemini-2.5-flash',
  });
  assertEquals([used.length, used[0].p_failed, used[0].p_in, used[0].p_out], [1, true, 10, 705]);
  assert((sent.generationConfig as { maxOutputTokens: number }).maxOutputTokens >= 5000);
});

Deno.test('a refused key ends in a failed ask', async () => {
  const f = deps(
    Response.json({ type: 'error', error: { type: 'authentication_error', message: 'no' } }, {
      status: 401,
    }),
  );
  await runSms(f.d, job);
  assertEquals(f.saved[0].p_drafts, []);
  assert(String(f.saved[0].p_error).length > 0);
});

Deno.test('lengths and odd answers', () => {
  assertEquals(maxLetters('en', 1), 160);
  assertEquals(maxLetters('bn', 9), 201);
  assertEquals(cleanDrafts({ drafts: 'x' }), []);
});

Deno.test("the platform's key: taken from the worker's secrets, and a refusal never blames the institution", async () => {
  let key = '';
  const problems: Record<string, unknown>[] = [];
  const d: Deps = {
    env: {
      SUPABASE_URL: 'https://db.test',
      SUPABASE_SERVICE_ROLE_KEY: 'svc',
      PLATFORM_AI_ANTHROPIC_KEY: 'sk-ant-platform',
    },
    fetch: ((input: string | URL | Request, init?: RequestInit) => {
      const url = input instanceof Request ? input.url : String(input);
      if (url.includes('/rest/v1/rpc/')) {
        if (url.endsWith('ai_worker_problem')) problems.push(JSON.parse(String(init?.body)));
        return Promise.resolve(new Response('', { status: 200 }));
      }
      key = new Headers(input instanceof Request ? input.headers : init?.headers).get(
        'authorization',
      ) ??
        '';
      return Promise.resolve(
        Response.json({ type: 'error', error: { type: 'authentication_error', message: 'no' } }, {
          status: 401,
        }),
      );
    }) as typeof fetch,
    now: () => 0,
    defer: () => {},
  };
  await runSms(d, { ...job, keys: { claude: 'platform' } });
  assertEquals(key, 'Bearer sk-ant-platform');
  assertEquals(problems[0].p_problem, 'error');
  assertEquals(problems[0].p_pause_minutes, 30);

  // without the secret nothing is asked
  key = '';
  await runSms({ ...d, env: { ...d.env, PLATFORM_AI_ANTHROPIC_KEY: undefined } }, {
    ...job,
    keys: { claude: 'platform' },
  });
  assertEquals(key, '');
});

Deno.test('a plan: only groups that were asked about, each once', () => {
  const x = (key: string, message = 'Hi') => ({ key, why: 'w', message });
  assertEquals(
    cleanPlan({ suggestions: [x('hot'), x('hot', 'again'), x('nobody'), x('quiet_14', ' ')] }, [
      'hot',
      'quiet_14',
    ]),
    [x('hot')],
  );
  assertEquals(cleanPlan('no', ['hot']), []);
});

Deno.test('a plan is asked with group sizes and saved as suggestions', async () => {
  const f = deps(Response.json({
    id: 'm',
    type: 'message',
    role: 'assistant',
    model: 'claude-sonnet-5-5',
    content: [{
      type: 'text',
      text:
        '{"suggestions": [{"key": "hot", "why": "Close to a yes", "message": "Hi {first_name}"}]}',
    }],
    stop_reason: 'end_turn',
    stop_sequence: null,
    usage: {
      input_tokens: 1,
      output_tokens: 1,
      cache_read_input_tokens: 0,
      cache_creation_input_tokens: 0,
    },
  }));
  await runSms(f.d, {
    ...job,
    ask: {
      mode: 'plan',
      question: 'any',
      language: 'bn',
      groups: [{ key: 'hot', group: 'active', about: 'likely', count: 12, courses: ['B.Ed'] }],
      institution: 'Test One',
      courses: [],
    },
  });
  assertEquals(f.saved[0].p_plan, [{
    key: 'hot',
    why: 'Close to a yes',
    message: 'Hi {first_name}',
  }]);
  assert(f.prompt().includes('max_letters') && f.prompt().includes('12'));
});
