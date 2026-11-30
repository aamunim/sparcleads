import { assertEquals } from 'jsr:@std/assert@1';
import { handle, VERSION } from './handler.ts';

Deno.test('GET returns ok, version and time', async () => {
  const fixed = new Date('2026-11-30T00:00:00Z');
  const res = handle(new Request('http://local/health'), () => fixed);
  assertEquals(res.status, 200);
  assertEquals(res.headers.get('cache-control'), 'no-store');
  assertEquals(await res.json(), { ok: true, version: VERSION, time: '2026-11-30T00:00:00.000Z' });
});

Deno.test('other methods are refused', () => {
  const res = handle(new Request('http://local/health', { method: 'POST' }));
  assertEquals(res.status, 405);
});
