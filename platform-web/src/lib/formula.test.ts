import { readFileSync } from 'node:fs';
import { describe, expect, it } from 'vitest';
import { Day, evalFormula, parseFormula, withFormulas, type FormulaValue } from './formula';
import { ownShown, type FieldDef } from './webForm';

type Vectors = { today: string; fields: Record<string, [string, string | number | boolean | null]>; cases: { expr: string; expect?: string | number | boolean | null; error?: string }[] };
const vectors = JSON.parse(readFileSync(new URL('../../../shared/src/jvmTest/resources/formula_vectors.json', import.meta.url), 'utf8')) as Vectors;
const field = (key: string): FormulaValue => {
  const f = vectors.fields[key];
  if (!f) throw new Error('unknown');
  return f[0] === 'DATE' && f[1] ? Day.of(String(f[1])) : f[1];
};
const def = (key: string, type: string, config: object = {}) => ({ id: key, key, type, label_en: key, label_bn: key, help_en: null, help_bn: null, config, sort: 0, archived: false }) as FieldDef;

describe('formulas (D383)', () => {
  it.each(vectors.cases.filter((c) => c.error === undefined))('gives what the app gives: $expr', ({ expr, expect: want }) => {
    const got = evalFormula(parseFormula(expr), field, Day.of(vectors.today));
    if (typeof want === 'number') expect(got).toBeCloseTo(want, 9); else expect(got).toBe(want);
  });
  it('works out the calculated fields of a lead, one on another, and leaves the rest', () => {
    const defs = [
      def('gpa', 'decimal'), def('marks', 'integer'), def('group', 'dropdown', { options: [{ key: 'sci', label_en: 'Science', label_bn: 'বিজ্ঞান' }] }), def('merit', 'formula', { expression: 'gpa * 10 + marks', result_type: 'number' }),
      def('level', 'formula', { expression: "if(merit >= 100 and group = 'Science', 'Top', 'Usual')", result_type: 'text' }),
      def('days', 'formula', { expression: 'days_between(created_at, today())', result_type: 'number' }), def('bad', 'formula', { expression: 'gpa +', result_type: 'number' }),
      def('loop', 'formula', { expression: 'loop + 1', result_type: 'number' }), def('mixed', 'formula', { expression: 'name + 1', result_type: 'number' }),
    ];
    // 20:00 UTC is already the next day in Dhaka
    const got = withFormulas(defs, { gpa: 4.5, marks: 62, group: 'sci', merit: 1 }, { name: 'Rafi', created_at: '2026-12-01T20:00:00Z' }, 'Asia/Dhaka', new Date('2026-12-24T03:00:00Z'));
    expect(got).toEqual({ gpa: 4.5, marks: 62, group: 'sci', merit: 107, level: 'Top', days: 22, bad: null, loop: null, mixed: null });
    expect(withFormulas(defs.slice(0, 1), null, {}, 'Asia/Dhaka')).toEqual({});
  });
  it('shows a result as its kind', () => {
    const show = (result_type: string, v: unknown) => ownShown(def('x', 'formula', { result_type }), v, 'en', (s) => s)?.text;
    expect([show('number', 10 / 3), show('number', 0), show('money', 12500), show('yes_no', false), show('date', '2026-12-24'), show('text', 'Top'), show('number', null)])
      .toEqual(['3.33', '0', '৳12,500', 'No', '24 Dec 2026', 'Top', undefined]);
  });
});
