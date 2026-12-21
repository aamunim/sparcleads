import { describe, expect, it, vi } from 'vitest';
import { fetchOptout, optoutView, STOP_TOKEN, type OptoutInfo } from './optout';

const phone: OptoutInfo = { institution: 'Test One', slug: 'test-one', kind: 'phone', masked: '••••••••123', status: null };

describe('opt-out page (D294)', () => {
  it('takes only the 12-letter tokens the server makes', () => {
    expect(STOP_TOKEN.test('Ab12Cd34Ef56')).toBe(true);
    expect(STOP_TOKEN.test('Ab12Cd34Ef5')).toBe(false);
    expect(STOP_TOKEN.test('Ab12Cd34Ef5/')).toBe(false);
  });

  it('offers both stops, then only the wider one, then none', () => {
    expect(optoutView(phone).choices.map((c) => c.all)).toEqual([false, true]);
    expect(optoutView({ ...phone, status: 'opted_out' })).toMatchObject({ stopped: 'some' });
    expect(optoutView({ ...phone, status: 'opted_out' }).choices.map((c) => c.all)).toEqual([true]);
    expect(optoutView({ ...phone, status: 'opted_out_all' })).toMatchObject({ stopped: 'all', choices: [] });
    expect(optoutView({ ...phone, status: 'opted_in' }).stopped).toBeNull();
  });

  it('names email or SMS and WhatsApp by the link', () => {
    expect(optoutView(phone).choices[1].en).toContain('WhatsApp');
    expect(optoutView({ ...phone, kind: 'email' }).choices[1].en).toBe('Stop every email');
  });

  it('tells an unknown token from an unreachable server', async () => {
    vi.stubEnv('NEXT_PUBLIC_SUPABASE_URL', 'https://db.example');
    vi.stubEnv('NEXT_PUBLIC_SUPABASE_ANON_KEY', 'anon');
    const answer = (body: unknown, ok = true) => vi.fn(async () => ({ ok, json: async () => body }) as Response);
    expect(await fetchOptout('bad')).toBe('unknown');
    expect(await fetchOptout('Ab12Cd34Ef56', answer(null))).toBe('unknown');
    expect(await fetchOptout('Ab12Cd34Ef56', answer(null, false))).toBeNull();
    expect(await fetchOptout('Ab12Cd34Ef56', answer(phone))).toEqual(phone);
    vi.unstubAllEnvs();
  });
});
