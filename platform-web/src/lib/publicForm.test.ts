import { afterEach, describe, expect, it, vi } from 'vitest';
import { bdMobile, errorText, fetchFormInfo, tabTitle, validate, type FormFields, type FormInfo } from './publicForm';

const info: FormInfo = {
  open: true,
  institution: 'Green College',
  short_name: 'GC',
  inviter: { code: 'ABCD-EFGH', name: 'Rahim Uddin' },
  courses: [{ id: 'c1', name: 'B.Ed' }],
};

const fields: FormFields = {
  name: 'Karim',
  phone: '01300000301',
  course_id: 'c1',
  education: 'HSC',
  call_time: 'সন্ধ্যা',
  area: '',
  note: '',
};

describe('bdMobile', () => {
  it('cleans what people type', () => {
    expect(bdMobile('+880 1300-000301')).toBe('01300000301');
    expect(bdMobile('8801300000301')).toBe('01300000301');
    expect(bdMobile('০১৩০০০০০৩০১')).toBe('01300000301');
    expect(bdMobile('0120000030')).toBeNull();
  });
});

describe('validate', () => {
  it('needs a name, a mobile and one of the offered courses', () => {
    expect(validate(fields, info)).toBeNull();
    expect(validate({ ...fields, name: ' ' }, info)).toBe('name');
    expect(validate({ ...fields, phone: '123' }, info)).toBe('phone');
    expect(validate({ ...fields, course_id: 'other' }, info)).toBe('course');
    expect(validate({ ...fields, course_id: '' }, { ...info, courses: [] })).toBeNull();
  });
});

describe('texts', () => {
  it('names the inviter in the tab title', () => {
    expect(tabTitle(info)).toBe('Rahim Uddin আপনাকে আমন্ত্রণ জানিয়েছেন · GC');
    expect(tabTitle({ ...info, inviter: { code: 'x', name: null } })).toBe('ভর্তির আবেদন · GC');
  });
  it('falls back to a general error', () => {
    expect(errorText('busy')).toContain('কয়েক মিনিট');
    expect(errorText('whatever')).toBe(errorText('invalid'));
  });
});

describe('fetchFormInfo', () => {
  afterEach(() => vi.unstubAllEnvs());

  it('refuses malformed codes without asking the server', async () => {
    vi.stubEnv('NEXT_PUBLIC_SUPABASE_URL', 'https://db.example.org');
    vi.stubEnv('NEXT_PUBLIC_SUPABASE_ANON_KEY', 'anon');
    const fetcher = vi.fn();
    expect(await fetchFormInfo('green', 'public_refer', 'bad code!', fetcher)).toEqual({ open: false });
    expect(fetcher).not.toHaveBeenCalled();
  });

  it('posts the slug, form and code, uncached', async () => {
    vi.stubEnv('NEXT_PUBLIC_SUPABASE_URL', 'https://db.example.org');
    vi.stubEnv('NEXT_PUBLIC_SUPABASE_ANON_KEY', 'anon');
    const fetcher = vi.fn(async () => new Response(JSON.stringify(info), { status: 200 }));
    expect(await fetchFormInfo('green', 'public_refer', 'ABCD-EFGH', fetcher as unknown as typeof fetch)).toEqual(info);
    const [url, init] = fetcher.mock.calls[0] as unknown as [string, RequestInit];
    expect(url).toBe('https://db.example.org/rest/v1/rpc/public_form_info');
    expect(JSON.parse(init.body as string)).toEqual({ p_slug: 'green', p_form_key: 'public_refer', p_ref: 'ABCD-EFGH' });
    expect(init.cache).toBe('no-store');
  });
});
