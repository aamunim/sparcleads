import { describe, expect, it, vi } from 'vitest';
import { fetchOptout, optoutView, STOP_TOKEN, submitOptout, type OptoutInfo } from './optout';

const phone: OptoutInfo = { institution: 'Test One', slug: 'test-one', kind: 'phone', masked: '••••••••123', status: null };

describe('opt-out page (D294)', () => {
  it('takes only the 12-letter tokens the server makes', () => {
    expect(STOP_TOKEN.test('aaaaaaaaaaaa')).toBe(true);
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
    expect(await fetchOptout('aaaaaaaaaaaa', answer(null))).toBe('unknown');
    expect(await fetchOptout('aaaaaaaaaaaa', answer(null, false))).toBeNull();
    expect(await fetchOptout('aaaaaaaaaaaa', answer(phone))).toEqual(phone);
    vi.unstubAllEnvs();
  });

  it('records a stop and names what went wrong', async () => {
    vi.stubEnv('NEXT_PUBLIC_SUPABASE_URL', 'https://db.example');
    vi.stubEnv('NEXT_PUBLIC_SUPABASE_ANON_KEY', 'anon');
    const answer = (body: unknown, ok = true) => vi.fn<typeof fetch>(async () => ({ ok, json: async () => body }) as Response);
    const good = answer(true);
    expect(await submitOptout('aaaaaaaaaaaa', false, 'Mail', good)).toEqual({ ok: true });
    expect(JSON.parse(String(good.mock.calls[0][1]?.body))).toEqual({ p_token: 'aaaaaaaaaaaa', p_all: false, p_user_agent: 'Mail' });
    expect(await submitOptout('aaaaaaaaaaaa', false, null, answer(false))).toMatchObject({ error: 'unknown' });
    expect(await submitOptout('aaaaaaaaaaaa', false, null, answer({ code: '54000' }, false))).toMatchObject({ error: 'busy' });
    expect(await submitOptout('../x', false, null, good)).toMatchObject({ error: 'unknown' });
    vi.unstubAllEnvs();
  });
});
