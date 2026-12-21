import { describe, expect, it } from 'vitest';
import { articleFromForm, tipFromForm, tourFromForm, tourProblem, votesText } from './helpEditor';

const form = (o: Record<string, string | string[]>) => (k: string) => {
  const v = o[k];
  return v === undefined ? [] : Array.isArray(v) ? v : [v];
};

describe('help editor (D292)', () => {
  it('reads an article', () => {
    const a = articleFromForm(form({
      key: ' Import-Leads ', title_en: 'Import', title_bn: 'ইমপোর্ট', body_en: 'How\n', body_bn: 'কীভাবে',
      category: 'leads', tags: 'csv, excel', roles: 'admin', module_key: '', min_version_code: 'x', status: 'published',
    }));
    expect(a).toMatchObject({ key: 'import-leads', tags: ['csv', 'excel'], roles: ['admin'], module_key: null, min_version_code: 1, body_en: 'How\n' });
  });

  it('reads a tip', () => {
    expect(tipFromForm(form({ tip_key: 'leads.star', title_en: 'Star', article_key: '' }))).toMatchObject({ article_key: null, status: 'published' });
  });

  it('keeps the filled steps of a tour and checks them', () => {
    const steps: Record<string, string> = {};
    for (let i = 0; i < 3; i++) {
      Object.assign(steps, { [`step${i}_anchor`]: `a${i}`, [`step${i}_title_en`]: 'T', [`step${i}_title_bn`]: 'ট',
        [`step${i}_body_en`]: 'B', [`step${i}_body_bn`]: 'ব' });
    }
    const t = tourFromForm(form({ key: 'home', roles: ['caller', 'boss'], ...steps, step1_module: 'fees' }));
    expect((t.steps as unknown[]).length).toBe(3);
    expect(t.roles).toEqual(['caller']);
    expect(tourProblem(t)).toBeNull();
    const short = tourFromForm(form({ key: 'home', step0_anchor: 'a' }));
    expect(tourProblem(short)).toBe('A tour has 3 to 8 steps.');
    expect(tourProblem({ steps: [...(t.steps as object[]), { anchor: '', title_en: 'x', title_bn: 'x', body_en: 'x', body_bn: 'x' }] }))
      .toContain('Step 4');
  });

  it('says how an article is rated', () => {
    expect(votesText(0, 0)).toBe('No votes yet');
    expect(votesText(3, 1)).toBe('👍 3 · 👎 1 (75 %)');
  });
});
