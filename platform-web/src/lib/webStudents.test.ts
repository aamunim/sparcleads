import { describe, expect, it } from 'vitest';
import { studentParams, studentsHref, yearOf } from './webStudents';

const a = '00000000-0000-4000-8000-000000000001';
const b = '00000000-0000-4000-8000-000000000002';
const y = (id: string, is_current: boolean) => ({ id, name: id, status: 'open', is_current });

describe('the year shown', () => {
  it('is the current one when there is one', () => {
    expect(yearOf({}, [y(a, true), y(b, false)])).toBe(a);
    expect(yearOf({}, [y(a, true), y(b, true)])).toBeNull(); // one per level: all of them
    expect(yearOf({}, [])).toBeNull();
  });
  it('or the chosen one, or all', () => {
    expect(yearOf({ year: b }, [y(a, true), y(b, false)])).toBe(b);
    expect(yearOf({ year: 'all' }, [y(a, true)])).toBeNull();
    expect(yearOf({ year: b }, [y(a, true)])).toBe(a); // not one of theirs
  });
});

describe('what the server is asked', () => {
  it('takes only what it knows', () => {
    expect(studentParams({ chip: 'papers_missing', sort: 'name', course: a, batch: b, q: ' Rahim ', page: '3' }, a, true))
      .toEqual({ limit: 50, offset: 100, chip: 'papers_missing', sort: 'name', course_id: a, batch_id: b, year_id: a, q: 'Rahim' });
    expect(studentParams({ chip: 'x', sort: 'y', course: 'z' }, null, true)).toEqual({ limit: 50, offset: 0, chip: 'all', sort: 'newest' });
  });
  it('and nothing about money without the right to fees', () => {
    expect(studentParams({ chip: 'fee_due', sort: 'fee_due' }, null, false)).toMatchObject({ chip: 'all', sort: 'newest' });
    expect(studentParams({ chip: 'fee_due', sort: 'fee_due' }, null, true)).toMatchObject({ chip: 'fee_due', sort: 'fee_due' });
  });
});

describe('the address', () => {
  it('goes back to page 1 for a new filter, not for an open student', () => {
    expect(studentsHref({ chip: 'mine', page: '2' }, { lead: a })).toBe(`/app/students?chip=mine&page=2&lead=${a}`);
    expect(studentsHref({ chip: 'mine', page: '2' }, { chip: '' })).toBe('/app/students');
  });
});
