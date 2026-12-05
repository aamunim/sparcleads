import { afterEach, describe, expect, it, vi } from 'vitest';
import { codeError, fetchSelf, paperState, sessionCookie, stepMark, todo, type SelfInfo } from './selfService';

const TOKEN = 'a'.repeat(43);

describe('selfService', () => {
  afterEach(() => vi.unstubAllEnvs());

  it('binds the session cookie to the link', () => {
    expect(sessionCookie(TOKEN)).toEqual({ name: 'ss', path: `/a/${TOKEN}` });
  });

  it('lists what is still to do, nothing after admission', () => {
    const info: SelfInfo = {
      active: true,
      papers_missing: 2,
      payment: { head: 'Admission fee', amount: 5000, expires_at: '2026-12-10T00:00:00Z' },
      offer: { result: 'selected', confirm_by: null },
    };
    expect(todo(info)).toEqual(['ভর্তি নিশ্চিত করুন', 'Admission fee পরিশোধ করুন', '2টি কাগজ জমা দিন']);
    expect(todo({ ...info, admitted: true })).toEqual([]);
  });

  it('marks steps and papers', () => {
    expect(stepMark('done')).toBe('✓');
    expect(stepMark('current')).toBe('⏳');
    expect(paperState('missing')).toBe('জমা হয়নি');
    expect(codeError('nope')).toBe(codeError('network'));
  });

  it('does not ask the server about a malformed token', async () => {
    vi.stubEnv('NEXT_PUBLIC_SUPABASE_URL', 'https://db.example.org');
    vi.stubEnv('NEXT_PUBLIC_SUPABASE_ANON_KEY', 'anon');
    const fetcher = vi.fn();
    expect(await fetchSelf('short', null, null, fetcher)).toEqual({ active: false });
    expect(fetcher).not.toHaveBeenCalled();
  });

  it('sends the token, the session and the browser, uncached', async () => {
    vi.stubEnv('NEXT_PUBLIC_SUPABASE_URL', 'https://db.example.org');
    vi.stubEnv('NEXT_PUBLIC_SUPABASE_ANON_KEY', 'anon');
    const fetcher = vi.fn(async () => new Response(JSON.stringify({ active: true, first_name: 'Afsana' }), { status: 200 }));
    const info = await fetchSelf(TOKEN, 'sess', 'Mozilla', fetcher as unknown as typeof fetch);
    expect(info?.first_name).toBe('Afsana');
    const [url, init] = fetcher.mock.calls[0] as unknown as [string, RequestInit];
    expect(url).toBe('https://db.example.org/rest/v1/rpc/self_info');
    expect(JSON.parse(init.body as string)).toEqual({ p_token: TOKEN, p_session: 'sess', p_user_agent: 'Mozilla' });
    expect(init.cache).toBe('no-store');
  });
});
