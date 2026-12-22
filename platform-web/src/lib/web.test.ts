import { describe, expect, it } from 'vitest';
import { makeT } from './consoleText';
import { activeWebNav, browserLabel, defaultInstitution, enterable, hoursMinutes, inBangla, passwordProblem, type Boot, type Membership } from './web';

const m = (id: string, more: Partial<Membership> = {}): Membership => ({
  institution_id: id, slug: id, name: id, name_bn: null, institution_status: 'active', is_account_owner: false, role_key: 'admin', membership_status: 'active', ...more,
});
const boot = (memberships: Membership[], last: string | null = null): Boot => ({
  profile: { id: 'me', full_name: 'Asha', must_change_password: false, last_institution_id: last }, current_institution_id: null, memberships,
});

describe('which institution', () => {
  it('leaves out what cannot be entered', () => {
    const list = [m('a'), m('b', { membership_status: 'pending' }), m('c', { institution_status: 'suspended' }),
      m('d', { institution_status: 'pending_deletion' }), m('e', { institution_status: 'pending_deletion', is_account_owner: true }), m('f', { institution_status: 'read_only' })];
    expect(enterable(boot(list)).map((x) => x.institution_id)).toEqual(['a', 'e', 'f']);
  });
  it('opens the only one or the last one, else asks', () => {
    expect(defaultInstitution(boot([m('a')]))).toBe('a');
    expect(defaultInstitution(boot([m('a'), m('b')], 'b'))).toBe('b');
    expect(defaultInstitution(boot([m('a'), m('b')], 'gone'))).toBeNull();
    expect(defaultInstitution(boot([]))).toBeNull();
  });
  it('uses the Bangla name when there is one', () => {
    expect([inBangla(m('a', { name_bn: 'আশা' }), 'bn'), inBangla(m('a', { name_bn: ' ' }), 'bn'), inBangla(m('a', { name_bn: 'আশা' }), 'en')]).toEqual(['আশা', 'a', 'a']);
  });
});

describe('small rules', () => {
  it('finds the menu item', () => {
    expect([activeWebNav('/app'), activeWebNav('/app/nothing')]).toEqual(['/app', null]);
  });
  it('writes talk time', () => {
    expect([0, 20, 90, 3725, 7170].map(hoursMinutes)).toEqual([[0, 0], [0, 1], [0, 2], [1, 2], [2, 0]]);
  });
  it('names the browser', () => {
    expect(browserLabel('Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0 Safari/537.36')).toBe('Chrome, Windows');
    expect(browserLabel('Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15) AppleWebKit/605 (KHTML, like Gecko) Version/17 Safari/605')).toBe('Safari, Mac');
    expect(browserLabel('Mozilla/5.0 (Windows NT 10.0) AppleWebKit/537.36 Chrome/130.0 Safari/537.36 Edg/130.0')).toBe('Edge, Windows');
    expect(browserLabel('')).toBe('Browser');
  });
  it('explains a refused password', () => {
    expect(passwordProblem({ ok: true })).toBeNull();
    const text = (c: Parameters<typeof passwordProblem>[0]) => makeT('bn')(...passwordProblem(c)!);
    expect(text({ ok: false, problem: 'short', min_length: 10 })).toContain('10');
    expect(text({ ok: false, problem: 'reused', no_reuse_last: 3 })).toContain('3');
    expect(text({ ok: false, problem: 'common' })).toContain('সহজে');
  });
});
