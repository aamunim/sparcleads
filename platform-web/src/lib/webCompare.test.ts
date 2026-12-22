import { describe, expect, it } from 'vitest';
import { chosen, compareAsk, compareFrom, compareHref, detailText, moved, pct, rankMove, readCompare, scaled, showNumber, span, spanB, SPANS } from './webCompare';

const t = (s: string, ...a: unknown[]) => s.replace(/\{(\d)\}/g, (_, i) => String(a[Number(i)]));

describe('comparing people and periods', () => {
  it('reads what the app saved', () => {
    const saved = {
      people: ['u1'], names: { u1: 'Asha' }, groups: [{ name: 'All', kind: 'all' }, { name: 'North', kind: 'team', team_id: 't1' }],
      period_a: 'lastquarter', period_b: 'sameyear', metrics: ['fees', 'calls'], team_history: 'current', filters: { course_ids: ['c1'] },
    };
    expect(compareFrom(saved)).toEqual(saved);
    expect(readCompare(new URLSearchParams(compareHref(compareFrom(saved), 'r', 'calls').split('?')[1]).get('c')!)).toEqual(saved);
    const odd = compareFrom({ people: [1, 'a', 'a'], groups: [{ kind: 'x' }, null], period_a: 'ever', metrics: ['nope'], filters: { stage_ids: ['s'] } });
    expect([odd.people, odd.groups, odd.period_a, odd.metrics.length, odd.filters]).toEqual([['a'], [], 'thismonth', 5, {}]);
    expect([chosen(odd), chosen(readCompare('{oops'))]).toEqual([true, false]);
  });
  it('works out the periods', () => {
    const on = (k: string, d = '2026-12-23') => Object.values(span(k, d)).join(' '); // a Wednesday
    expect(on('thisweek')).toBe('2026-12-19 2026-12-23');
    expect(on('lastweek')).toBe('2026-12-12 2026-12-18');
    expect(on('lastmonth', '2026-03-31')).toBe('2026-02-01 2026-02-28');
    expect(on('lastmonth', '2027-01-05')).toBe('2026-12-01 2026-12-31');
    expect(on('thisquarter')).toBe('2026-10-01 2026-12-23');
    expect(on('lastquarter', '2027-02-10')).toBe('2026-10-01 2026-12-31');
    expect(on('lastyear')).toBe('2025-01-01 2025-12-31');
    expect(on('last7')).toBe('2026-12-17 2026-12-23');
    for (const k of Object.keys(SPANS)) expect(span(k, '2028-02-29').from <= span(k, '2028-02-29').to).toBe(true);
    const a = span('thismonth', '2026-12-23');
    expect(spanB('previous', a, '2026-12-23')).toEqual({ from: '2026-11-08', to: '2026-11-30' });
    expect(spanB('sameyear', { from: '2028-02-29', to: '2028-02-29' }, '')).toEqual({ from: '2027-02-28', to: '2027-02-28' });
    expect(compareAsk(compareFrom({ period_b: 'lastyear' }), '2026-12-23').b.from).toBe('2025-01-01');
  });
  it('compares fairly', () => {
    const p = { from: '', to: '', days: 10, work_days: 8 };
    expect([scaled('calls', 40, 'day', p), scaled('calls', 40, 'work', p), scaled('avg_call_sec', 40, 'day', p), scaled('calls', undefined, 'total', p)]).toEqual([4, 5, 40, null]);
    expect([pct(12, 10), pct(5, 0), pct(-5, -10)]).toEqual([20, null, 50]);
    expect(moved(12, 10, false)).toEqual({ text: '▲20%', good: true });
    expect(moved(12, 10, true).good).toBe(false);
    expect(moved(5, 0, false)).toEqual({ text: '▲', good: true });
    expect(moved(3, 3, false)).toEqual({ text: '0%', good: null });
    expect([rankMove(1, 3), rankMove(4, 2), rankMove(2, 2), rankMove(null, 1)]).toEqual(['↑2', '↓2', '', '']);
  });
  it('writes numbers and records', () => {
    expect([showNumber('talk_sec', 5400, t), showNumber('avg_call_sec', 32.4, t), showNumber('fees', 125000, t), showNumber('calls', 4.25, t), showNumber('calls', null, t)])
      .toEqual(['90 min', '32 s', '৳1,25,000', '4.3', '—']);
    expect(detailText('calls', 'phone · no_answer · 35s', t)).toBe('Phone · No answer · 35 s');
    expect(detailText('followups_done', 'lead', t)).toBe('lead');
    expect(detailText('calls', null, t)).toBe('');
  });
});
