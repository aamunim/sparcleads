import { describe, expect, it } from 'vitest';
import { isValidSlug, publicPath } from './publicPath';

describe('publicPath', () => {
  it('builds paths under /i/<slug>', () => {
    expect(publicPath('green-college')).toBe('/i/green-college');
    expect(publicPath('green-college', '/apply')).toBe('/i/green-college/apply');
  });

  it('rejects bad slugs', () => {
    expect(isValidSlug('ab')).toBe(false);
    expect(isValidSlug('Green')).toBe(false);
    expect(() => publicPath('../x', 'apply')).toThrow();
  });
});
