import { afterEach, describe, expect, it, vi } from 'vitest';
import { fetchResults, resultsView, type PublicResults } from './publicResults';

const TOKEN = 'a'.repeat(43);
const lottery: PublicResults = {
  kind: 'lottery',
  institution: 'Green School',
  slug: 'green-school',
  title: 'Class 6 lottery',
  course: 'Class 6',
  year: '2027',
  confirm_by: '2027-01-10T12:00:00Z',
  rows: [
    { no: '7', result: 'waitlist', wait_no: 2 },
    { no: '3', result: 'selected' },
    { no: '9', result: 'waitlist', wait_no: 1 },
  ],
};

describe('resultsView', () => {
  it('splits winners and the waitlist in order', () => {
    const v = resultsView(lottery);
    expect(v.heading).toBe('Lottery result');
    expect(v.subtitle).toBe('Class 6 lottery · Class 6 · 2027');
    expect(v.selected.map((r) => r.no)).toEqual(['3']);
    expect(v.waitlist.map((r) => r.no)).toEqual(['9', '7']);
    expect(v.deadline).toContain('2027');
  });

  it('labels a merit list by admit card', () => {
    const v = resultsView({ ...lottery, kind: 'merit', confirm_by: null });
    expect(v.numberLabel).toBe('Admit card');
    expect(v.deadline).toBeNull();
  });
});

describe('fetchResults', () => {
  afterEach(() => vi.unstubAllEnvs());

  it('refuses a bad token without calling out', async () => {
    vi.stubEnv('NEXT_PUBLIC_SUPABASE_URL', 'https://x.supabase.co');
    vi.stubEnv('NEXT_PUBLIC_SUPABASE_ANON_KEY', 'anon');
    const f = vi.fn();
    expect(await fetchResults('green-school', 'short', f as unknown as typeof fetch)).toBeNull();
    expect(f).not.toHaveBeenCalled();
  });

  it('only shows a result under its own institution', async () => {
    vi.stubEnv('NEXT_PUBLIC_SUPABASE_URL', 'https://x.supabase.co');
    vi.stubEnv('NEXT_PUBLIC_SUPABASE_ANON_KEY', 'anon');
    const f = vi.fn(async () => new Response(JSON.stringify(lottery), { status: 200 }));
    expect(await fetchResults('green-school', TOKEN, f as unknown as typeof fetch)).toEqual(lottery);
    expect(await fetchResults('other-school', TOKEN, f as unknown as typeof fetch)).toBeNull();
  });
});
