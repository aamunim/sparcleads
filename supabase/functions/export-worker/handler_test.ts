import { assertEquals } from 'jsr:@std/assert@1';
import { cell, toCsv } from './csv.ts';
import { handle } from './handler.ts';

const env = {
  SUPABASE_URL: 'https://db.example',
  SUPABASE_SERVICE_ROLE_KEY: 'service',
  PUSH_SEND_SECRET: 's',
};
const INST = 'i1';

function fake(cancelAfterFirst = false) {
  const uploads: string[] = [];
  const reports: { p_status: string }[] = [];
  let removed: string[] = [];
  const fetcher = ((input: string | URL | Request, init?: RequestInit): Promise<Response> => {
    const url = String(input);
    const body = init?.body
      ? JSON.parse(typeof init.body === 'string' && url.includes('/rpc/') ? init.body : 'null')
      : null;
    const reply = (v: unknown) => Promise.resolve(Response.json(v));
    if (url.endsWith('/rpc/export_claim')) {
      return reply({ id: 'j1', institution_id: INST, format: 'csv', slug: 'one' });
    }
    if (url.endsWith('/rpc/export_tables')) return reply(['memberships', 'roles']);
    if (url.endsWith('/rpc/export_page')) {
      return reply(
        body.p_table === 'roles'
          ? [{ institution_id: INST, key: 'owner', name_bn: 'মালিক, প্রধান' }]
          : [{ institution_id: INST, user_id: 'u1', role_key: 'owner' }],
      );
    }
    if (url.endsWith('/rpc/export_report')) {
      reports.push(body);
      return reply(cancelAfterFirst && body.p_status === 'running' ? 'cancelled' : body.p_status);
    }
    if (url.includes('/storage/v1/object/exports/') && init?.method === 'POST') {
      uploads.push(url.split('/exports/')[1]);
      return reply({});
    }
    if (url.endsWith('/storage/v1/object/exports') && init?.method === 'DELETE') {
      removed = JSON.parse(String(init.body)).prefixes;
      return reply([]);
    }
    return Promise.resolve(new Response('unexpected', { status: 500 }));
  }) as typeof fetch;
  return { fetcher, uploads, reports, removed: () => removed };
}

Deno.test('csv quotes commas and quotes, keeps Bangla, writes objects as JSON', () => {
  assertEquals(cell('মালিক, প্রধান'), '"মালিক, প্রধান"');
  assertEquals(cell('say "hi"'), '"say ""hi"""');
  assertEquals(cell('01300000001'), '01300000001');
  assertEquals(cell({ a: 1 }), '"{""a"":1}"');
  assertEquals(toCsv([{ a: 1, b: null }]), 'a,b\r\n1,\r\n');
});

Deno.test('refuses calls without the shared secret', async () => {
  const f = fake();
  const res = await handle(new Request('http://x', { method: 'POST' }), { env, fetch: f.fetcher });
  assertEquals(res.status, 401);
});

Deno.test('writes one CSV per table and a manifest, then reports ready', async () => {
  const f = fake();
  const res = await handle(
    new Request('http://x', { method: 'POST', headers: { 'x-push-secret': 's' } }),
    { env, fetch: f.fetcher },
  );
  assertEquals((await res.json()).status, 'ready');
  assertEquals(f.uploads, ['i1/j1/memberships.csv', 'i1/j1/roles.csv', 'i1/j1/manifest.json']);
  assertEquals(f.reports.at(-1)!.p_status, 'ready');
});

Deno.test('a cancelled export removes its partial files', async () => {
  const f = fake(true);
  const res = await handle(
    new Request('http://x', { method: 'POST', headers: { 'x-push-secret': 's' } }),
    { env, fetch: f.fetcher },
  );
  assertEquals((await res.json()).status, 'cancelled');
  assertEquals(f.removed(), ['i1/j1/memberships.csv']);
});
