import { describe, expect, it } from 'vitest';
import { columnsFrom, filtered, hrefWith, listParams, pageOf, waLink, when, type View } from './webLeads';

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
