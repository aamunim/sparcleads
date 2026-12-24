import { describe, expect, it } from 'vitest';
import { change, heatHours, niceMax, percent, periodOf, reportsHref, todayIn, trendFrom, waCsv } from './webReports';

const id = '00000000-0000-4000-8000-000000000001';

describe('the period', () => {
  const today = '2026-12-22'; // a Tuesday
  it('is worked out on the institution\'s day', () => {
    expect(todayIn('Asia/Dhaka', new Date('2026-12-21T19:00:00Z'))).toBe('2026-12-22');
    expect(todayIn('UTC', new Date('2026-12-21T19:00:00Z'))).toBe('2026-12-21');
  });
  it('knows its names', () => {
    expect(periodOf({}, today)).toEqual({ key: 'month', from: '2026-12-01', to: today });
    expect(periodOf({ period: 'week' }, today)).toEqual({ key: 'week', from: '2026-12-19', to: today });
    expect(periodOf({ period: 'week' }, '2026-12-19').from).toBe('2026-12-19'); // Saturday itself
    expect(periodOf({ period: 'week' }, '2026-12-25').from).toBe('2026-12-19'); // Friday
    expect(periodOf({ period: 'last_month' }, '2027-01-05')).toEqual({ key: 'last_month', from: '2026-12-01', to: '2026-12-31' });
    expect(periodOf({ period: '30' }, today).from).toBe('2026-11-23');
    expect(periodOf({ period: 'year' }, today).from).toBe('2026-01-01');
  });
  it('takes own dates only when they are right', () => {
    expect(periodOf({ from: '2026-02-01', to: '2026-02-28' }, today)).toEqual({ key: 'own', from: '2026-02-01', to: '2026-02-28' });
    for (const [from, to] of [['2026-02-30', '2026-03-01'], ['2026-03-02', '2026-03-01'], ['2024-01-01', '2026-01-01'], ['x', 'y']]) {
      expect(periodOf({ from, to }, today).key).toBe('month');
    }
  });
  it('shows at most 200 days one by one', () => {
    expect(trendFrom('2026-01-01', '2026-07-19')).toBe('2026-01-01'); // 200 days
    expect(trendFrom('2026-01-01', '2026-07-20')).toBe('2026-01-02');
  });
});

describe('the numbers', () => {
  it('never divide by nothing', () => {
    expect([percent(1, 3), percent(0, 0), change(12, 10), change(5, 10), change(5, 0)]).toEqual([33, null, 20, -50, null]);
  });
  it('round the axis up', () => {
    expect([0, 4, 7, 10, 11, 37, 41, 120, 900].map(niceMax)).toEqual([4, 4, 10, 10, 20, 40, 50, 200, 1000]);
  });
  it('widen the hours only when there are calls then', () => {
    expect([heatHours([])[0], heatHours([]).at(-1)]).toEqual([9, 20]);
    expect([heatHours([{ dow: 0, hour: 7, calls: 1, connected: 0 }])[0], heatHours([{ dow: 0, hour: 22, calls: 1, connected: 0 }]).at(-1)]).toEqual([7, 22]);
  });
});

describe('the address', () => {
  it('drops own dates for a named period, and what is not an id', () => {
    expect(reportsHref({ from: '2026-02-01', to: '2026-02-28', person: id }, { period: 'week' })).toBe(`/app/reports?period=week&person=${id}`);
    expect(reportsHref({ period: 'week' }, { period: '' })).toBe('/app/reports');
    expect(reportsHref({ person: 'x' }, {})).toBe('/app/reports');
  });
});

describe('the WhatsApp table', () => {
  it('has the total first, then every group with its numbers', () => {
    const n = (key: string, opens: number, name?: string) => ({ key, name, opens, sent: 2, called: 1, estimated: 0, unknown: 1, replied: 1 });
    const rows = waCsv({ total: n('', 5), people: [n('u', 5, 'Karim')], days: [n('2026-12-24', 5)], sources: [n('board', 4), n('new_place', 1)], templates: [] }, (s) => s);
    expect(rows.map((r) => r.slice(0, 3))).toEqual([
      ['Part', 'Name', 'Opened'], ['Total', '', 5], ['Person', 'Karim', 5], ['Day', '2026-12-24', 5], ['Opened from', 'Board', 4], ['Opened from', 'Other', 1],
    ]);
    expect(new Set(rows.map((r) => r.length))).toEqual(new Set([8]));
  });
});
