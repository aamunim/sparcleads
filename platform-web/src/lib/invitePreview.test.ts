import { afterEach, describe, expect, it, vi } from 'vitest';
import { fetchPreview, joinView } from './invitePreview';

describe('joinView', () => {
  it('shows the institution and role for a valid invite', () => {
    const v = joinView({ state: 'valid', institution_name: 'Green College', role_name_en: 'Counsellor', role_name_bn: 'কাউন্সেলর', inviter_name: 'Asha' });
    expect(v.ok).toBe(true);
    expect(v.titleEn).toBe('Green College');
    expect(v.bodyEn).toBe('Asha invited you as Counsellor.');
    expect(v.bodyBn).toContain('কাউন্সেলর');
  });

  it('names the inviter when the invite expired', () => {
    const v = joinView({ state: 'expired', inviter_name: 'Asha' });
    expect(v.ok).toBe(false);
    expect(v.bodyEn).toBe('Ask Asha for a new invite.');
  });

  it('treats a missing preview as not valid', () => {
    expect(joinView(null).titleEn).toBe('This invite is not valid');
  });
});

describe('fetchPreview', () => {
  afterEach(() => vi.unstubAllEnvs());

  it('returns null without Supabase settings', async () => {
    vi.stubEnv('NEXT_PUBLIC_SUPABASE_URL', '');
    expect(await fetchPreview('a'.repeat(43))).toBeNull();
  });

  it('refuses a malformed token without calling the server', async () => {
    vi.stubEnv('NEXT_PUBLIC_SUPABASE_URL', 'https://x.supabase.co');
    vi.stubEnv('NEXT_PUBLIC_SUPABASE_ANON_KEY', 'anon');
    const fetcher = vi.fn();
    expect(await fetchPreview('../etc', fetcher as unknown as typeof fetch)).toBeNull();
    expect(fetcher).not.toHaveBeenCalled();
  });

  it('posts the token to the public RPC', async () => {
    vi.stubEnv('NEXT_PUBLIC_SUPABASE_URL', 'https://x.supabase.co');
    vi.stubEnv('NEXT_PUBLIC_SUPABASE_ANON_KEY', 'anon');
    const fetcher = vi.fn().mockResolvedValue(new Response(JSON.stringify({ state: 'valid' }), { status: 200 }));
    const token = 'b'.repeat(43);
    expect(await fetchPreview(token, fetcher as unknown as typeof fetch)).toEqual({ state: 'valid' });
    const [url, init] = fetcher.mock.calls[0];
    expect(url).toBe('https://x.supabase.co/rest/v1/rpc/invitation_preview');
    expect(JSON.parse(init.body)).toEqual({ p_token: token });
  });
});
