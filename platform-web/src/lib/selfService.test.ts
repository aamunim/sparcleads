import { readdirSync, readFileSync } from 'node:fs';

import { afterEach, describe, expect, it, vi } from 'vitest';
import {
  stepError,
  testCalendar,
  codeError,
  dhakaDay,
  feeHead,
  formLabel,
  dhakaTime,
  fetchSelf,
  fileError,
  fitWithin,
  placePicture,
  ruleProblem,
  ruleText,
  acceptFor,
  formError,
  formPayload,
  paperState,
  rawValues,
  sessionCookie,
  stepMark,
  todo,
  type SelfInfo,
} from './selfService';
import type { PublicField } from './publicForm';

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
    expect(todo(info)).toEqual(['ভর্তির প্রস্তাবের উত্তর দিন', 'ভর্তি ফি পরিশোধ করুন', '2টি কাগজ জমা দিন']);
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

describe('the form and the papers (D316)', () => {
  it('asks for the form first, until it is sent', () => {
    expect(todo({ active: true, form: 'todo', papers_missing: 1 })).toEqual(['আপনার ফর্ম পূরণ করুন', '1টি কাগজ জমা দিন']);
    expect(todo({ active: true, form: 'draft' })).toEqual(['ফর্মটি শেষ করে জমা দিন']);
    expect(todo({ active: true, form: 'submitted' })).toEqual([]);
    expect(paperState('waiting')).toBe('পাঠানো হয়েছে, অফিস দেখছে');
  });

  it('turns saved answers into what the inputs hold, and back', () => {
    const fields = [{ key: 'gpa', type: 'decimal', label_bn: 'জিপিএ', required: true }] as PublicField[];
    const raw = rawValues({ gpa: 4.5, yes: true, many: ['a', 'b'], none: null });
    expect(raw).toEqual({ gpa: '4.5', yes: true, many: ['a', 'b'] });
    expect(formPayload({ name: 'A' }, fields, raw, true)).toEqual({ name: 'A', custom: { gpa: 4.5 } });
  });

  it('keeps a half-typed number in the draft but does not send it', () => {
    const fields = [{ key: 'gpa', type: 'decimal', label_bn: 'জিপিএ', required: true }] as PublicField[];
    expect(formPayload({}, fields, { gpa: '4..' }, true)).toBeNull();
    expect(formPayload({}, fields, { gpa: '4..' }, false)).toEqual({ custom: { gpa: '4..' } });
  });

  it('makes big pictures smaller and leaves small ones', () => {
    expect(fitWithin(4000, 3000)).toEqual([1600, 1200]);
    expect(fitWithin(800, 600)).toEqual([800, 600]);
    expect(fileError('type')).toContain('PDF');
    expect(formError('nope')).toBe(formError('network'));
  });
});

describe('the rule of a paper (D378)', () => {
  it('puts the whole photo on a picture of the exact size', () => {
    expect(placePicture(3000, 4000, { width: 300, height: 300 })).toEqual({ width: 300, height: 300, x: 37, y: 0, w: 225, h: 300 });
    expect(placePicture(4000, 3000, { img_kb: 100 })).toEqual({ width: 1600, height: 1200, x: 0, y: 0, w: 1600, h: 1200 });
  });
  it('says what is wrong before the file goes up', () => {
    expect(ruleProblem('application/pdf', 10, { accept: 'image' })).toBe('only_image');
    expect(ruleProblem('image/png', 10, { accept: 'pdf' })).toBe('only_pdf');
    expect(ruleProblem('application/pdf', 600_000, { pdf_kb: 500 })).toBe('pdf_big');
    expect(ruleProblem('image/png', 9_000_000, { img_kb: 100 })).toBeUndefined();
    expect(ruleProblem('application/pdf', 10, null)).toBeUndefined();
    expect(ruleText({ accept: 'pdf', pdf_kb: 500 })).toBe('শুধু PDF · PDF সর্বোচ্চ ৫০০ KB');
    expect(ruleText({ width: 300, height: 300 }, 'en')).toBe('');
    expect(acceptFor({ accept: 'pdf' })).toBe('application/pdf');
  });
});

describe('the test and the offer (D317)', () => {
  const booked = { at: '2027-01-15T04:00:00Z', place: 'Main campus, Mirpur', card: 'S0001' };

  it('asks for a test time, and for an answer only while one can be given', () => {
    expect(todo({ active: true, tests_to_book: 1 })).toEqual(['ভর্তি পরীক্ষার সময় বেছে নিন']);
    expect(todo({ active: true, offer: { result: 'selected', answer: 'accepted' } })).toEqual([]);
    expect(todo({ active: true, offer: { result: 'selected', late: true } })).toEqual([]);
  });

  it('writes the time in words people use', () => {
    expect(dhakaTime('2027-01-15T04:00:00Z')).toMatch(/জানু.*, সকাল ১০:০০$/);
    expect(dhakaTime('2027-01-15T18:05:00Z')).toMatch(/, রাত ১২:০৫$/);
    expect(dhakaTime('nope')).toBe('');
  });

  it('makes a calendar file for the booked time', () => {
    const ics = testCalendar({ key: 'k', name: 'Science test', booked }, 'Test College');
    expect(ics).toContain('DTSTART:20270115T040000Z');
    expect(ics).toContain('LOCATION:Main campus\\, Mirpur');
    expect(testCalendar({ key: 'k', name: 'Science test' }, 'x')).toBeNull();
    expect(stepError('full')).toContain('অন্য একটি সময়');
  });
});

describe('the page in English (D353)', () => {
  it('says the same things', () => {
    const at = '2027-01-15T04:00:00Z'; // 10:00 in Dhaka, a Friday
    expect([dhakaDay(at, 'en'), dhakaTime(at, 'en'), dhakaTime('2027-01-15T06:05:00Z', 'en')]).toEqual(['15 January', 'Friday 15 January, 10:00 AM', 'Friday 15 January, 12:05 PM']);
    expect([codeError('wrong', 'en'), formError(null, 'en'), stepError('full', 'en'), paperState('waiting', 'en'), formLabel('email', 'en'), feeHead('Admission fee', 'en')])
      .toEqual(['The code does not match. Try again.', 'No connection. Check the internet and try again.', 'The last seat at this time was just taken. Choose another time.', 'Sent, the office is checking', 'Email', 'Admission fee']);
    expect(todo({ active: true, form: 'draft', tests_to_book: 1, papers_missing: 1, payment: { head: 'Form fee', amount: 500 } }, 'en'))
      .toEqual(['Finish and send your form', 'Choose a time for the admission test', 'Pay the form fee', 'Give 1 paper']);
  });
  it('has an English text beside every Bangla one', () => {
    const dir = 'src/app/a/[token]';
    const src = readdirSync(dir, { recursive: true, encoding: 'utf8' }).filter((f) => /\.tsx$/.test(f)).map((f) => readFileSync(`${dir}/${f}`, 'utf8')).join('\n');
    // left alone: comments, the title and the closed link (both languages), and the printed paper, which has its own language
    const bare = src.split('\n').filter((l) => /[\u0985-\u09B9]/.test(l) && !/w\(|^\s*\/\/|title:|language === 'en'|bn \?|<h1>এই লিংকটি|<p>ভর্তি অফিস থেকে/.test(l));
    expect(bare).toEqual([]);
  });
});
