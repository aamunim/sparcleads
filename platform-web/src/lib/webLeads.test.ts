import { describe, expect, it } from 'vitest';
import { daysOf, filterSettings, moreOffered } from './webLeadFilters';
import { columnsFrom, filtered, hrefWith, listParams, moreColumns, pageOf, waLink, when, type View } from './webLeads';

const id = (n: number) => `00000000-0000-4000-8000-00000000000${n}`;
const view: View = { id: id(9), name: 'Quiet', sort: 'score', chip: true, filters: { last_contacted: '7', stage_ids: [id(1)], limit: 5000, q: 'x' } };

describe('what the list is asked for', () => {
  it('starts with open leads by next call', () => {
    expect(listParams({}, 'me')).toEqual({ sort: 'next_call', limit: 50, offset: 0 });
  });
  it('takes chips, choices, search and page from the address', () => {
    expect(listParams({ chip: 'mine', stage: id(1), rating: 'hot', course: id(2), q: ' Rahim ', notes: '1', sort: 'name', page: '3' }, 'me')).toEqual({
      assigned_to: ['me'], stage_ids: [id(1)], ratings: ['hot'], course_ids: [id(2)], q: 'Rahim', notes_too: true, sort: 'name', limit: 50, offset: 100,
    });
    expect(listParams({ chip: 'late', who: 'none' }, 'me')).toMatchObject({ next_call: 'overdue', assigned_to: ['none'] });
    expect(listParams({ chip: 'new' }, 'me').sort).toBe('newest');
  });
  it('drops what is not a choice', () => {
    expect(listParams({ stage: 'x', rating: 'boiling', sort: 'drop table', chip: 'zz', who: '1', page: '-4' }, 'me')).toEqual({ sort: 'next_call', limit: 50, offset: 0 });
    expect([pageOf({ page: 'abc' }), pageOf({ page: '2.7' })]).toEqual([1, 2]);
  });
  it('starts from a view, and a choice replaces the same filter', () => {
    expect(listParams({}, 'me', view)).toEqual({ last_contacted: '7', stage_ids: [id(1)], sort: 'score', limit: 50, offset: 0 });
    expect(listParams({ stage: id(2), sort: 'name' }, 'me', view)).toMatchObject({ last_contacted: '7', stage_ids: [id(2)], sort: 'name' });
  });
});

describe('the other filters (D379)', () => {
  it('asks the server in its own words', () => {
    expect(listParams({ tag: id(3), added: '7d', touched: 'no_7d', papers: 'missing', ai: 'hot', visit: '2026-12-10..2026-12-01', act: 'no_answer_3' }, 'me')).toMatchObject({
      tag_ids: [id(3)], added: '7d', last_contacted: 'no_7d', papers: 'missing', ai_levels: ['hot'], visit: { from: '2026-12-01', to: '2026-12-10' },
      activity: { kind: 'call', outcome: 'no_answer', min: 3 },
    });
    expect(listParams({ chip: 'late', next: 'tomorrow' }, 'me').next_call).toBe('tomorrow');
  });
  it('drops what is not a choice', () => {
    expect(listParams({ tag: 'x', added: 'soon', fee: '2026-12-01..2026-12-02', act: 'constructor', admitted: '2026-02-30..2026-03-01' }, 'me')).toEqual({ sort: 'next_call', limit: 50, offset: 0 });
    expect([daysOf('2026-12-01'), daysOf('2026-12-01..'), daysOf('2026-12-01..2026-12-02..2026-12-03'), daysOf(undefined)]).toEqual([null, null, null, null]);
  });
  it('stays in the address and counts as filtered', () => {
    expect(hrefWith({ tag: id(3), page: '2' }, { added: '7d' })).toBe(`/app/leads?tag=${id(3)}&added=7d`);
    expect([filtered({ added: '7d' }), filtered({ added: 'soon' })]).toEqual([true, false]);
  });
  it('offers what the institution switched on, in its order, and what is in use', () => {
    const s = filterSettings({ fields: [{ key: 'papers', enabled: true }, { key: 'added', enabled: true }, { key: 'fee', enabled: false }, { key: 'tags', enabled: true }] });
    const keys = (q = {}) => moreOffered(s, q, (l) => l !== 'tags').map((f) => f.key);
    expect(keys().slice(0, 2)).toEqual(['papers', 'added']);
    expect([keys().includes('fee'), keys({ fee: 'paid' }).includes('fee'), keys().includes('tag')]).toEqual([false, true, false]);
    expect(moreOffered(filterSettings(undefined), {}, () => true)).toHaveLength(17);
  });
});

describe('addresses', () => {
  it('changes a part and goes back to page 1', () => {
    expect(hrefWith({ chip: 'mine', page: '4' }, { stage: id(1) })).toBe(`/app/leads?chip=mine&stage=${id(1)}`);
    expect(hrefWith({ chip: 'mine', page: '4' }, { lead: id(2) })).toBe(`/app/leads?chip=mine&page=4&lead=${id(2)}`);
    expect(hrefWith({ chip: 'mine', msg: 'x' }, { chip: '' })).toBe('/app/leads');
  });
  it('knows when something is filtered', () => {
    expect([filtered({}), filtered({ sort: 'name' }), filtered({ chip: 'open' }), filtered({ chip: 'late' }), filtered({ q: 'a' })]).toEqual([false, false, false, true, true]);
  });
});

describe('cells', () => {
  it('keeps the chosen columns in the table order', () => {
    expect(columnsFrom(undefined)).toEqual(['phone', 'stage', 'rating', 'course', 'who', 'next', 'touch']);
    expect(columnsFrom('added.phone.nope')).toEqual(['phone', 'added']);
    expect(columnsFrom('')).toEqual([]);
    expect(columnsFrom('own_gpa.own_gone.phone', ['hostel', 'gpa'])).toEqual(['phone', 'own_gpa']);
  });
  it('reads more only for the columns that need it', () => {
    expect(moreColumns(['phone', 'papers'])).toBeNull();
    expect(moreColumns(['area', 'tags', 'own_gpa'])).toBe('id, lead_tags(tag_id), area, custom');
  });
  it('makes a WhatsApp link', () => {
    expect([waLink('01300000001'), waLink('+8801300000001'), waLink('+971 50 000 0000'), waLink(''), waLink(null)]).toEqual([
      'https://wa.me/8801300000001', 'https://wa.me/8801300000001', 'https://wa.me/971500000000', null, null]);
  });
  it('writes a time in the institution\'s zone', () => {
    const now = new Date('2026-12-22T10:00:00Z');
    expect(when('2026-12-22T20:30:00Z', 'en', 'Asia/Dhaka', now)).toMatch(/^23 Dec, 2:30 am$/i);
    expect(when('2025-01-05T04:00:00Z', 'en', 'Asia/Dhaka', now)).toContain('2025');
    expect(when('2026-12-22T20:30:00Z', 'bn', 'Asia/Dhaka', now)).toMatch(/^23 .*2:30/);
    expect(when(null, 'en', 'Asia/Dhaka')).toBe('');
  });
});
