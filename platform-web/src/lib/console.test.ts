import { describe, expect, it } from 'vitest';
import {
  announcementFromForm,
  couponFromForm,
  auditArgs,
  auditCsv,
  canSuspend,
  dhakaLocalToIso,
  dhakaTime,
  inviteUrl,
  modulesFromText,
  planLimitsFromForm,
  slugFromName,
  statusLabel,
  supportReplyArgs,
} from './console';
import { SLUG } from './publicPath';

describe('console rules', () => {
  it('makes a valid short name from a name', () => {
    expect(slugFromName('Green School, Dhaka')).toBe('green-school-dhaka');
    expect(slugFromName('  ABC  College ')).toBe('abc-college');
    expect(SLUG.test(slugFromName('Green School, Dhaka'))).toBe(true);
    expect(slugFromName('x'.repeat(60)).length).toBe(40);
  });

  it('labels statuses and knows which can be suspended', () => {
    expect(statusLabel('read_only')).toBe('Read-only');
    expect(canSuspend('trial')).toBe(true);
    expect(canSuspend('suspended')).toBe(false);
    expect(canSuspend('deleted')).toBe(false);
  });

  it('builds the invite link on this site', () => {
    expect(inviteUrl('https://app.example.com', '/join/abc')).toBe('https://app.example.com/join/abc');
  });
});

describe('support reply', () => {
  it('needs a person and some text', () => {
    const f = new FormData();
    f.set('chat_user', 'u1');
    f.set('body', '   ');
    expect(supportReplyArgs(f)).toBeNull();
    f.set('body', ' Fixed in 1.5 ');
    expect(supportReplyArgs(f)).toEqual({ p_chat_user: 'u1', p_body: 'Fixed in 1.5', p_reply_to: null });
    f.set('reply_to', 'm1');
    expect(supportReplyArgs(f)?.p_reply_to).toBe('m1');
  });
  it('shows Dhaka time', () => {
    expect(dhakaTime('2026-12-05T18:30:00Z')).toContain('6 Dec');
    expect(dhakaTime(null)).toBe('');
  });
});

describe('plan form', () => {
  it('reads limits and modes', () => {
    const f: Record<string, string> = { max_members: '10', mode_members: 'hard', max_open_leads: '', mode_open_leads: 'hard', max_branches: '-1' };
    const l = planLimitsFromForm((k) => f[k] ?? null, ['members', 'open_leads', 'branches']);
    expect(l.members).toEqual({ max: 10, mode: 'hard' });
    expect(l.open_leads).toEqual({ max: null, mode: 'hard' });
    expect(l.branches).toEqual({ max: null, mode: 'soft' });
  });
  it('treats an empty module list as all modules', () => {
    expect(modulesFromText(' ')).toBeNull();
    expect(modulesFromText('leads, sms,')).toEqual(['leads', 'sms']);
  });
});

describe('announcements and audit', () => {
  it('reads the announcement form', () => {
    const f: Record<string, string[]> = {
      title_en: [' Hi '], title_bn: ['হাই'], severity: [''], plans: ['trial', ''], roles: ['owner'],
      institutions: ['11111111-1111-4111-8111-111111111111 nope'], starts_at: ['2026-12-06T09:30'], push: ['on'],
    };
    const a = announcementFromForm((k) => f[k] ?? []);
    expect(a.title_en).toBe('Hi');
    expect(a.severity).toBe('info');
    expect(a.push).toBe(true);
    expect(a.starts_at).toBe('2026-12-06T09:30:00+06:00');
    expect(a.ends_at).toBeNull();
    expect(a.audience).toEqual({ plans: ['trial'], statuses: [], roles: ['owner'], institutions: ['11111111-1111-4111-8111-111111111111'], below_version: '' });
    expect(dhakaLocalToIso('soon')).toBeNull();
  });
  it('builds audit filters and CSV', () => {
    expect(auditArgs({ action: 'plan.', from: '2026-12-01', to: 'x', before: '12' })).toEqual({
      p_action: 'plan.', p_institution: undefined, p_from: '2026-12-01', p_to: undefined, p_before: 12, p_limit: 50,
    });
    const csv = auditCsv([{ at: 't', actor: 'Sumi', action: 'plan.set', institution: 'A, B', reason: null, after: { k: 1 } }]);
    expect(csv.split('\n')[1]).toBe('t,Sumi,plan.set,"A, B",,"{""k"":1}"');
  });
});

describe('couponFromForm', () => {
  it('turns the form into the saved coupon', () => {
    const f: Record<string, string> = { code: ' welcome20 ', kind: 'percent', value: '20', months: '', plans: 'starter, growth', valid_to: '2026-12-31', active: 'on' };
    expect(couponFromForm((k) => f[k] ?? null)).toEqual({
      code: 'WELCOME20', kind: 'percent', value: 20, months: null, plans: ['starter', 'growth'],
      valid_to: '2026-12-31T23:59:59+06:00', max_total: null, new_only: false, active: true,
    });
  });
});
