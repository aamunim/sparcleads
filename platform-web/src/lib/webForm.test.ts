import { readFileSync } from 'node:fs';
import { describe, expect, it } from 'vitest';
import { WEB_BN } from './webBn';
import { BN } from './consoleBn';
import { customToSave, EMPTY, nextValues, ownFields, problems, readValues, rulesFrom, sectionsOf, toRow, valuesFrom, type FieldDef, type Values, ownShown } from './webForm';

const def = (key: string, type: string, config = {}, sort = 0): FieldDef => ({ id: key, key, type, label_en: key, label_bn: key, help_en: null, help_bn: null, config, sort, archived: false });
const v = (x: Partial<Values>): Values => ({ ...EMPTY, name: 'Rahim', phone: '01300000001', ...x });
const none = rulesFrom(null);
const all = { courses: true, branches: true };

describe('the layout', () => {
  const r = rulesFrom({
    clear_hidden_on_save: true,
    sections: [
      { fields: [{ key: 'name' }, { key: 'email', required: true }, { key: 'area', hidden: true }, { key: 'b' }] },
      { title_en: 'School', title_bn: 'স্কুল', fields: [{ key: 'a', required: true, show_if: { key: 'hostel', values: ['true'] } }, { key: 'hostel' }] },
    ],
  });
  const defs = [def('hostel', 'yes_no'), def('a', 'text'), def('b', 'integer'), def('c', 'text', { required: true }), def('sum', 'formula'), { ...def('old', 'text'), archived: true }];
  it('orders, hides and requires', () => {
    expect(ownFields(defs, r, v({})).map((f) => f.key)).toEqual(['b', 'hostel', 'c']);
    expect(ownFields(defs, r, v({ custom: { hostel: 'true' } })).map((f) => [f.key, f.required])).toEqual([['b', false], ['a', true], ['hostel', false], ['c', true]]);
    expect(sectionsOf(ownFields(defs, r, v({ custom: { hostel: 'true' } })), r).map((g) => [g.title?.title_en ?? null, g.fields.map((f) => f.key)])).toEqual([[null, ['b', 'c']], ['School', ['a', 'hostel']]]);
  });
  it('shows a field for a course only', () => {
    const by = (key: string, x: Partial<Values>) => ownFields([def('a', 'text')], rulesFrom({ sections: [{ fields: [{ key: 'a', show_if: { key, values: ['p'] } }] }] }), v(x)).length;
    expect([by('source', { source_id: 'p' }), by('source', {}), by('branch', { branch_id: 'p' }), by('branch', { branch_id: 'q', custom: { branch: 'p' } })]).toEqual([1, 0, 1, 0]);
    // several conditions: all of them, or any (D388)
    const two = (match: string | undefined, x: Partial<Values>) => ownFields([def('a', 'text')], rulesFrom({ sections: [{ fields: [{ key: 'a',
      show_if: { key: 'source', values: ['p'], match, more: [{ key: 'hostel', values: ['true'] }] } }] }] }), v(x)).length;
    expect([two('all', { source_id: 'p' }), two(undefined, { source_id: 'p' }), two('all', { source_id: 'p', custom: { hostel: 'true' } })]).toEqual([0, 0, 1]);
    expect([two('any', { source_id: 'p' }), two('any', { custom: { hostel: 'true' } }), two('any', {})]).toEqual([1, 1, 0]);
    const c = rulesFrom({ sections: [{ fields: [{ key: 'a', required: true, show_if: { key: 'course', values: ['sci', 'math'] } }] }] });
    const keys = (courses: string[]) => ownFields([def('a', 'text')], c, v({ courses })).map((f) => f.key);
    expect([keys([]), keys(['com']), keys(['com', 'sci'])]).toEqual([[], [], ['a']]);
  });
  it('clears what a condition hides, only when told to', () => {
    const base = { a: 'x', old: 'kept', c: 'c' };
    expect(customToSave(v({ custom: { a: 'x', c: 'c' } }), r, defs, base)).toEqual({ old: 'kept', c: 'c' });
    expect(customToSave(v({ custom: { a: 'x', c: 'c' } }), { ...r, clearHidden: false }, defs, base)).toBeNull();
  });
  it('asks for what is needed', () => {
    expect(problems(v({}), r, defs, all)).toEqual({ email: 'Fill this in.', course: 'Choose a course.', 'custom.c': 'Fill this in.' });
  });
});

describe('what is wrong', () => {
  const bad = (x: Partial<Values>) => Object.keys(problems(v({ courses: ['c'], ...x }), none, [], all));
  it('is found by field', () => {
    expect(bad({})).toEqual([]);
    expect(bad({ name: ' ' })).toEqual(['name']);
    expect(bad({ phone: '' })).toEqual(['phone']);
    expect(bad({ phone: '', whatsapp_same: false, whatsapp_username: '@rahim.u' })).toEqual([]);
    expect(bad({ whatsapp_same: false, whatsapp_number: '+44 7700 900123' })).toEqual([]);
    expect(bad({ whatsapp_same: false, whatsapp_number: '12', whatsapp_username: '1' })).toEqual(['whatsapp_number', 'whatsapp_username']);
    expect(bad({ phone: '0130', alt_phone: '1', guardian_phone: '2', email: 'x' })).toEqual(['phone', 'alt_phone', 'guardian_phone', 'email']);
  });
  it('counts own values too', () => {
    const defs = [def('n', 'integer'), def('d', 'decimal'), def('u', 'url'), def('p', 'phone')];
    expect(problems(v({ courses: ['c'], custom: { n: '১২', d: '3.5', u: 'example.com', p: '01300000002' } }), none, defs, all)).toEqual({});
    expect(Object.keys(problems(v({ courses: ['c'], custom: { n: '1.5', d: 'x', u: 'nope', p: '1' } }), none, defs, all))).toEqual(['custom.n', 'custom.d', 'custom.u', 'custom.p']);
  });
  it('is said in Bangla', () => {
    const src = readFileSync(new URL('./webForm.ts', import.meta.url), 'utf8');
    const texts = [...src.matchAll(/'([A-Z][^'\n]*\.)'/g)].map((m) => m[1]);
    expect(texts.length).toBeGreaterThan(12);
    expect(texts.filter((x) => !(x in WEB_BN) && !(x in BN))).toEqual([]);
  });
});

describe('what is saved', () => {
  it('is only the filled part of a new lead', () => {
    expect(toRow(v({ email: ' a@b.co ' }), false)).toEqual({ name: 'Rahim', phone: '01300000001', whatsapp_number: '01300000001', email: 'a@b.co' });
    expect(toRow(v({ whatsapp_same: false, whatsapp_username: '@Rahim.U', alt_phone_intro: 'nobody' }), false)).toEqual({ name: 'Rahim', phone: '01300000001', whatsapp_username: 'rahim.u' });
  });
  it('and everything of an edit, so a field can be emptied', () => {
    expect(toRow(v({}), true)).toMatchObject({ email: null, notes: null, whatsapp_username: null, rating: null, branch_id: null });
    expect(toRow(v({}), true)).not.toHaveProperty('source_id');
  });
  it('turns own values into what the server takes', () => {
    const defs = [def('n', 'integer'), def('y', 'yes_no'), def('m', 'multi_select'), def('u', 'url')];
    expect(customToSave(v({ custom: { n: '১২', y: 'false', m: 'a,b', u: 'example.com' } }), none, defs, {})).toEqual({ n: 12, y: false, m: ['a', 'b'], u: 'https://example.com' });
  });
  it('reads a lead back the same', () => {
    const lead = { name: 'Rahim', phone: '01300000001', whatsapp_number: '01300000001', email: null, custom: { m: ['a'], n: 3, z: null } };
    const back = valuesFrom(lead, ['c']);
    expect(back).toMatchObject({ whatsapp_same: true, whatsapp_number: '', email: '', courses: ['c'], custom: { m: 'a', n: '3' } });
    expect(customToSave(back, none, [def('m', 'multi_select'), def('n', 'integer')], lead.custom)).toBeNull();
    expect(valuesFrom({ ...lead, whatsapp_number: '01300000009' }, []).whatsapp_same).toBe(false);
  });
  it('keeps the source and courses for the next one', () => {
    expect(nextValues(v({ source_id: 's', courses: ['c'], notes: 'x' }))).toEqual({ ...EMPTY, source_id: 's', courses: ['c'] });
  });
  it('trusts nothing about its shape', () => {
    expect(readValues(null)).toEqual(EMPTY);
    expect(readValues({ name: 5, courses: ['c', 1], custom: { a: 'x', b: {} } })).toEqual({ ...EMPTY, courses: ['c'], custom: { a: 'x' } });
  });
});

describe('an own field to read', () => {
  const f = (type: string, config: FieldDef['config'] = {}): FieldDef => ({ id: type, key: type, type, label_en: type, label_bn: type, help_en: null, help_bn: null, config, sort: 1, archived: false });
  const show = (type: string, v: unknown, config: FieldDef['config'] = {}) => ownShown(f(type, config), v, 'en', (s) => s);
  const options = [{ key: 'a', label_en: 'One', label_bn: 'এক' }, { key: 'b', label_en: 'Two' }];
  it('names choices and leaves out what is empty', () => {
    expect([show('dropdown', 'a', { options }), show('dropdown', 'gone', { options }), show('multi_select', ['a', 'b'], { options }), show('yes_no', false)]).toEqual([{ text: 'One' }, { text: 'gone' }, { text: 'One, Two' }, { text: 'No' }]);
    expect(ownShown(f('multi_select', { options }), ['a', 'b'], 'bn', (s) => s)).toEqual({ text: 'এক, Two' });
    expect([show('text', ''), show('text', null), show('multi_select', []), show('rating', 0), show('text', { x: 1 }), ownShown({ ...f('text'), archived: true }, 'x', 'en', (s) => s)]).toEqual([null, null, null, null, null, null]);
  });
  it('writes numbers, dates and links', () => {
    expect([show('integer', 0), show('currency', 125000), show('rating', 4), show('date', '2010-03-05')]).toEqual([{ text: '0' }, { text: '৳1,25,000' }, { text: '★★★★' }, { text: '5 Mar 2010' }]);
    expect([show('phone', '01300000001'), show('url', 'https://example.com'), show('url', 'javascript:alert(1)')]).toEqual([{ text: '01300000001', href: 'tel:01300000001' }, { text: 'https://example.com', href: 'https://example.com' }, { text: 'javascript:alert(1)' }]);
  });
});
