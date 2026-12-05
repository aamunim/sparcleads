import { describe, expect, it } from 'vitest';
import {
  canSuspend,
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
