import { assertEquals } from 'jsr:@std/assert@1';
import { handle, sniff } from './handler.ts';

const PDF = new TextEncoder().encode('%PDF-1.7 test');
const env = { SUPABASE_URL: 'https://db.test', SUPABASE_SERVICE_ROLE_KEY: 'service' };

function request(bytes: Uint8Array<ArrayBuffer>, name = 'ssc.pdf') {
  const f = new FormData();
  f.set('token', 'tok');
  f.set('session', 'ses');
  f.set('paper', 'abc');
  f.set('file', new File([bytes], name, { type: 'application/pdf' }));
  return new Request('https://fn.test/self-upload', { method: 'POST', body: f });
}

function server(
  storage: number,
  begin: unknown = { ok: true, id: 'f1', path: 'i/l/f1.pdf' },
  trash: string[] = [],
) {
  const calls: { url: string; method: string; body: unknown }[] = [];
  const fake = (url: string | URL | Request, init?: RequestInit) => {
    const u = String(url);
    const body = typeof init?.body === 'string' ? JSON.parse(init.body) : init?.body;
    calls.push({ url: u.replace('https://db.test', ''), method: init?.method ?? 'GET', body });
    if (u.endsWith('self_upload_begin')) return Promise.resolve(Response.json(begin));
    if (u.endsWith('self_upload_done')) return Promise.resolve(Response.json(trash));
    if (u.endsWith('self_upload_trashed')) {
      return Promise.resolve(new Response(null, { status: 204 }));
    }
    return Promise.resolve(
      new Response('{}', { status: init?.method === 'DELETE' ? 200 : storage }),
    );
  };
  return { calls, deps: { env, fetch: fake as typeof fetch } };
}

Deno.test('the type comes from the bytes', () => {
  assertEquals(sniff(PDF), 'application/pdf');
  assertEquals(sniff(new Uint8Array([0xff, 0xd8, 0xff, 0xe0])), 'image/jpeg');
  assertEquals(sniff(new TextEncoder().encode('RIFF1234WEBPVP8 ')), 'image/webp');
  assertEquals(sniff(new TextEncoder().encode('PK\x03\x04')), null);
  assertEquals(sniff(new Uint8Array()), null);
});

Deno.test('a paper is stored and then waits for a check', async () => {
  const s = server(200);
  const out = await (await handle(request(PDF), s.deps)).json();
  assertEquals(out, { ok: true });
  assertEquals(s.calls.map((c) => c.url), [
    '/rest/v1/rpc/self_upload_begin',
    '/storage/v1/object/applicant-papers/i/l/f1.pdf',
    '/rest/v1/rpc/self_upload_done',
  ]);
  assertEquals(s.calls[0].body, {
    p_token: 'tok',
    p_session: 'ses',
    p_paper: 'abc',
    p_name: 'ssc.pdf',
    p_mime: 'application/pdf',
    p_size: PDF.length,
  });
  assertEquals(s.calls[2].body, { p_id: 'f1', p_ok: true });
});

Deno.test('a program named like a picture never reaches the database', async () => {
  const s = server(200);
  const out =
    await (await handle(request(new TextEncoder().encode('MZ not a picture'), 'photo.jpg'), s.deps))
      .json();
  assertEquals(out, { ok: false, error: 'type' });
  assertEquals(s.calls.length, 0);
});

Deno.test('what the database refuses is not stored', async () => {
  const s = server(200, { ok: false, error: 'code' });
  assertEquals(await (await handle(request(PDF), s.deps)).json(), { ok: false, error: 'code' });
  assertEquals(s.calls.length, 1);
});

Deno.test('a failed upload is taken back and leftovers are removed', async () => {
  const s = server(500, undefined, ['i/l/f1.pdf']);
  assertEquals(await (await handle(request(PDF), s.deps)).json(), { ok: false, error: 'network' });
  assertEquals(s.calls[2].body, { p_id: 'f1', p_ok: false });
  assertEquals(s.calls[3], {
    url: '/storage/v1/object/applicant-papers',
    method: 'DELETE',
    body: { prefixes: ['i/l/f1.pdf'] },
  });
  assertEquals(s.calls[4].url, '/rest/v1/rpc/self_upload_trashed');
});
