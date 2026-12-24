import { assertEquals } from 'jsr:@std/assert@1';
import { type Deps, handle, segments, work } from './handler.ts';
import { DB_ENV } from '../_shared/billing/fake.ts';

type Seen = { method: string; url: string; body: unknown; headers: Headers };

function setup(routes: [string, (s: Seen) => unknown][], key = true) {
  const calls: Seen[] = [];
  const deps: Deps = {
    env: {
      ...DB_ENV,
      PUSH_SEND_SECRET: 'worker-secret',
      ...(key ? { PLATFORM_ELEVENLABS_KEY: 'k' } : {}),
    },
    defer: () => {},
    fetch: ((input: string, init?: RequestInit) => {
      const raw = init?.body;
      const s = {
        method: init?.method ?? 'GET',
        url: String(input),
        body: typeof raw === 'string' ? JSON.parse(raw) : raw,
        headers: new Headers(init?.headers),
      };
      calls.push(s);
      const hit = routes.find(([k]) => s.url.includes(k));
      const out = hit ? hit[1](s) : null;
      return Promise.resolve(out instanceof Response ? out : Response.json(out));
    }) as typeof fetch,
  };
  return { deps, sent: (part: string) => calls.filter((c) => c.url.includes(part)) };
}
/** The claim gives this once, then nothing. */
const once = (w: unknown) => {
  let n = 0;
  return () => n++ ? { trash: [], notes: [] } : w;
};
const NOTE = { id: 'n1', path: 'i/l/n1.m4a', mime: 'audio/mp4' };
const WORDS = [
  { text: 'বাবার', start: 0.42, end: 0.8, type: 'word' },
  { text: ' ', type: 'spacing' },
  { text: 'সাথে', start: 0.9, end: 1.2, type: 'word' },
  { text: ' ', type: 'spacing' },
  { text: 'বলবে।', start: 1.3, end: 1.8, type: 'word' },
  { text: ' ', type: 'spacing' },
  { text: 'Friday', start: 2, end: 2.4, type: 'word' },
  { text: ' ', type: 'spacing' },
  { text: 'call', start: 5, end: 5.2, type: 'word' },
];

Deno.test('lines end at a sentence, a pause or when they get long', () => {
  assertEquals(segments(WORDS), [
    { s: 0.4, e: 1.8, t: 'বাবার সাথে বলবে।' },
    { s: 2, e: 2.4, t: 'Friday' },
    { s: 5, e: 5.2, t: 'call' },
  ]);
  const long = Array.from(
    { length: 40 },
    (_, i) => ({ text: 'word ', start: i / 10, end: i / 10, type: 'word' }),
  );
  assertEquals(segments(long).every((x) => x.t.length <= 90), true);
  assertEquals(segments([]), []);
});

Deno.test('a voice note gets its text', async () => {
  const s = setup([
    ['media_worker_claim', once({ trash: [], notes: [NOTE] })],
    ['/storage/', () => new Response('AUDIO')],
    [
      'elevenlabs',
      () => ({ text: ' বাবার সাথে বলবে। Friday call', words: WORDS, language_code: 'ben' }),
    ],
  ]);
  await work(s.deps);
  const asked = s.sent('elevenlabs')[0];
  assertEquals(asked.url, 'https://api.elevenlabs.io/v1/speech-to-text');
  assertEquals(asked.headers.get('xi-api-key'), 'k');
  const form = asked.body as FormData;
  assertEquals([form.get('model_id'), form.get('timestamps_granularity')], ['scribe_v2', 'word']);
  assertEquals(await (form.get('file') as File).text(), 'AUDIO');
  assertEquals(s.sent('media_worker_done')[0].body, {
    p_id: 'n1',
    p_text: 'বাবার সাথে বলবে। Friday call',
    p_segments: segments(WORDS),
    p_seconds: 6,
  });
});

Deno.test('a busy service is tried again, bad audio is not', async () => {
  for (const [status, again] of [[429, true], [401, true], [422, false]] as const) {
    const s = setup([
      ['media_worker_claim', once({ trash: [], notes: [NOTE] })],
      ['/storage/', () => new Response('AUDIO')],
      ['elevenlabs', () => Response.json({ detail: 'x' }, { status })],
    ]);
    await work(s.deps);
    assertEquals(s.sent('media_worker_done')[0].body, {
      p_id: 'n1',
      p_text: null,
      p_error: `ElevenLabs answered ${status}.`,
      p_again: again,
    });
  }
});

Deno.test('audio nobody needs is removed, also without a key', async () => {
  const s = setup([
    ['media_worker_claim', once({ trash: ['i/l/a.m4a'], notes: [] })],
    ['/storage/', () => []],
  ], false);
  await work(s.deps);
  assertEquals(s.sent('media_worker_claim')[0].body, { p_has_key: false });
  assertEquals(s.sent('/storage/')[0].method, 'DELETE');
  assertEquals(s.sent('/storage/')[0].body, { prefixes: ['i/l/a.m4a'] });
  assertEquals(s.sent('media_worker_trashed')[0].body, { p_paths: ['i/l/a.m4a'] });
});

Deno.test('what Storage did not remove stays on the list', async () => {
  const s = setup([
    ['media_worker_claim', once({ trash: ['i/l/a.m4a'], notes: [] })],
    ['/storage/', () => new Response(null, { status: 500 })],
  ]);
  await work(s.deps);
  assertEquals(s.sent('media_worker_trashed').length, 0);
});

Deno.test('only the database wakes it', () => {
  const { deps } = setup([['media_worker_claim', () => ({ trash: [], notes: [] })]]);
  const go = (h: Record<string, string>) =>
    handle(new Request('https://x/media-worker', { method: 'POST', headers: h }), deps).status;
  assertEquals(go({}), 401);
  assertEquals(go({ 'x-worker-secret': 'worker-secret' }), 202);
});
