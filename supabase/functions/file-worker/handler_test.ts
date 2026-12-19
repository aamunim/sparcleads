import { assert, assertEquals, assertRejects } from 'jsr:@std/assert@1';
import { type Deps, handle, work } from './handler.ts';
import { ilovepdfTest, removebgTest, ServiceError } from './services.ts';

type Call = { url: string; method: string; body: string; headers: Headers };

function fake(routes: (url: string, method: string, body: string) => Response | undefined) {
  const calls: Call[] = [];
  const fetcher = ((input: string | URL | Request, init?: RequestInit): Promise<Response> => {
    const url = input instanceof Request ? input.url : String(input);
    const method = init?.method ?? 'GET';
    const body = typeof init?.body === 'string' ? init.body : '';
    calls.push({ url, method, body, headers: new Headers(init?.headers) });
    return Promise.resolve(routes(url, method, body) ?? new Response('not found', { status: 404 }));
  }) as typeof fetch;
  return { calls, fetcher };
}

const json = (v: unknown, status = 200) =>
  new Response(JSON.stringify(v), { status, headers: { 'content-type': 'application/json' } });

const PUBLIC = 'project_public_0123456789abcdef0123456789abcdef';
const BG = 'AbCdEfGh12345678WxYz9876';
const SB = 'https://db.test';

function deps(fetcher: typeof fetch): Deps {
  let t = 0;
  return {
    env: { SUPABASE_URL: SB, SUPABASE_SERVICE_ROLE_KEY: 'service', PUSH_SEND_SECRET: 'shh' },
    fetch: fetcher,
    now: () => (t += 1000),
    uuid: () => 'new-uuid',
    defer: () => {},
  };
}

Deno.test('the worker only answers with the secret', () => {
  const d = deps(fake(() => undefined).fetcher);
  assertEquals(handle(new Request('https://x', { method: 'POST' }), d).status, 401);
  const ok = new Request('https://x', { method: 'POST', headers: { 'x-file-secret': 'shh' } });
  assertEquals(handle(ok, d).status, 202);
  assertEquals(handle(new Request('https://x'), d).status, 405);
});

Deno.test('iLovePDF test: the public key buys a token; a refused key is key_refused without the key in the error', async () => {
  const ok = fake((u) =>
    u.endsWith('/v1/auth')
      ? json({ token: 'jwt' })
      : u.endsWith('/v1/start/compress')
      ? json({ server: 'api9.test', task: 't1', remaining_files: 240 })
      : undefined
  );
  assertEquals(await ilovepdfTest(PUBLIC, ok.fetcher), 240);
  assertEquals(JSON.parse(ok.calls[0].body).public_key, PUBLIC);
  assertEquals(ok.calls[1].headers.get('authorization'), 'Bearer jwt');
  const bad = fake(() => json({ error: { message: 'Unauthorized' } }, 401));
  const e = await assertRejects(() => ilovepdfTest(PUBLIC, bad.fetcher), ServiceError);
  assertEquals(e.problem, 'key_refused');
  assert(!e.message.includes('0123456789abcdef'));
});

Deno.test('remove.bg test reads credits and free calls', async () => {
  const f = fake((u) =>
    u.endsWith('/v1.0/account')
      ? json({ data: { attributes: { credits: { total: 12.5 }, api: { free_calls: 40 } } } })
      : undefined
  );
  assertEquals(await removebgTest(BG, f.fetcher), 52);
  assertEquals(f.calls[0].headers.get('x-api-key'), BG);
  const poor = fake(() => json({ errors: [{ title: 'Insufficient credits' }] }, 402));
  assertEquals(
    (await assertRejects(() => removebgTest(BG, poor.fetcher), ServiceError)).problem,
    'no_credit',
  );
});

Deno.test('a PDF is read, shrunk, stored beside the original and reported', async () => {
  let claimed = false;
  const big = new Uint8Array(5000).fill(1);
  const small = new Uint8Array(1200).fill(2);
  const f = fake((u, m) => {
    if (u.endsWith('/rpc/file_worker_claim')) {
      if (claimed) return json({ tests: [], pdfs: [] });
      claimed = true;
      return json({
        tests: [{ institution_id: 'i', service: 'removebg', key: BG }],
        pdfs: [{
          id: 'f1',
          institution_id: 'i',
          name: 'Big.pdf',
          path: 'i/l/old.pdf',
          size: 5000,
          limit_kb: 2,
          key: PUBLIC,
        }],
      });
    }
    if (u.includes('/rpc/')) return new Response('', { status: 200 });
    if (u.endsWith('/storage/v1/object/lead-files/i/l/old.pdf') && m === 'GET') {
      return new Response(big);
    }
    if (u.endsWith('/storage/v1/object/lead-files/i/l/new-uuid.pdf') && m === 'POST') {
      return json({ Key: 'x' });
    }
    if (u.endsWith('/v1.0/account')) {
      return json({ data: { attributes: { credits: { total: 1 }, api: { free_calls: 0 } } } });
    }
    if (u.endsWith('/v1/auth')) return json({ token: 'jwt' });
    if (u.endsWith('/v1/start/compress')) {
      return json({ server: 'api9.test', task: 't1', remaining_files: 10 });
    }
    if (u === 'https://api9.test/v1/upload') return json({ server_filename: 's1' });
    if (u === 'https://api9.test/v1/process') return json({ status: 'TaskSuccess' });
    if (u === 'https://api9.test/v1/download/t1') return new Response(small);
    return undefined;
  });
  assertEquals(await work(deps(f.fetcher)), 2);
  const done = f.calls.find((c) => c.url.endsWith('/rpc/file_worker_pdf_done'))!;
  assertEquals(JSON.parse(done.body), {
    p_id: 'f1',
    p_ok: true,
    p_path: 'i/l/new-uuid.pdf',
    p_size: 1200,
    p_credits: 9,
  });
  const test = f.calls.find((c) => c.url.endsWith('/rpc/file_worker_test_done'))!;
  assertEquals(JSON.parse(test.body).p_credits, 1);
  const proc = f.calls.find((c) => c.url.endsWith('/v1/process'))!;
  assertEquals(JSON.parse(proc.body).compression_level, 'recommended');
});

Deno.test('an iLovePDF account out of credit is noted and the PDF is given back', async () => {
  let claimed = false;
  const f = fake((u) => {
    if (u.endsWith('/rpc/file_worker_claim')) {
      if (claimed) return json({ tests: [], pdfs: [] });
      claimed = true;
      return json({
        tests: [],
        pdfs: [{
          id: 'f1',
          institution_id: 'i',
          name: 'Big.pdf',
          path: 'i/l/old.pdf',
          size: 5000,
          limit_kb: 2,
          key: PUBLIC,
        }],
      });
    }
    if (u.includes('/rpc/')) return new Response('', { status: 200 });
    if (u.includes('/storage/v1/object/')) return new Response(new Uint8Array(10));
    if (u.endsWith('/v1/auth')) return json({ token: 'jwt' });
    if (u.endsWith('/v1/start/compress')) {
      return json({ error: { message: 'No remaining files' } }, 429);
    }
    return undefined;
  });
  await work(deps(f.fetcher));
  const problem = f.calls.find((c) => c.url.endsWith('/rpc/file_worker_problem'))!;
  assertEquals(JSON.parse(problem.body).p_problem, 'no_credit');
  const done = f.calls.find((c) => c.url.endsWith('/rpc/file_worker_pdf_done'))!;
  assertEquals(JSON.parse(done.body).p_ok, false);
});
