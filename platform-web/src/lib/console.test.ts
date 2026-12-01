import { describe, expect, it } from 'vitest';
import { canSuspend, inviteUrl, slugFromName, statusLabel } from './console';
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
