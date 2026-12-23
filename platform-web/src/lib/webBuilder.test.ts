import { describe, expect, it } from 'vitest';
import { builderHref, builderPeriod, configFrom, dims, filterCount, gridOf, keyName, readConfig, show, type OwnDim, type Row } from './webBuilder';

const t = (s: string, ...a: unknown[]) => s.replace(/\{(\d)\}/g, (_, i) => String(a[Number(i)]));
const own: OwnDim[] = [['lead', 'hostel'], ['student', 'blood'], ['payment', 'slip']].map(([entity, k]) => ({ dim: `field:${entity}.${k}`, entity, type: 'dropdown', label_en: k, label_bn: '', options: [] }));

describe('the report builder', () => {
  it('reads what the app saved', () => {
    const saved = { source: 'calls', measure: 'rate', group_by: ['person', 'detail'], period: 'lastmonth', prev_year: true, chart: 'heatmap', filters: { course_ids: ['c'], fields: { 'field:lead.hostel': ['true'] } } };
    expect(configFrom(saved)).toEqual(saved);
    expect(readConfig(new URLSearchParams(builderHref(configFrom(saved), 'r').split('?')[1]).get('c')!)).toEqual(saved);
    expect(filterCount(configFrom(saved).filters)).toBe(2);
  });
  it('drops what does not fit the source', () => {
    expect(configFrom({ source: 'leads', measure: 'sum', group_by: ['detail', 'field:payment.slip', 'stage', 'stage'], period: 'ever', filters: { fields: { 'field:student.blood': ['a'] } } }))
      .toEqual({ source: 'leads', measure: 'count', group_by: ['stage'], period: 'month', prev_year: false, chart: 'table', filters: {} });
    expect(configFrom({ source: 'leads', group_by: [] }).group_by).toEqual([]);
    expect([readConfig(undefined), readConfig('{oops')].map((c) => c.group_by)).toEqual([['course'], ['course']]);
  });
  it('offers what a source can be split by', () => {
    const keys = (s: Parameters<typeof dims>[0], d = false) => dims(s, own, d, false).map((x) => x.key);
    expect(keys('leads')).not.toContain('detail');
    expect(keys('leads')).not.toContain('department');
    expect(keys('leads', true)).toContain('department');
    expect(keys('admissions').filter((k) => k.startsWith('field'))).toEqual(['field:lead.hostel', 'field:student.blood']);
    expect(keys('payments').slice(-4)).toEqual(['hour', 'field:lead.hostel', 'field:student.blood', 'field:payment.slip']);
  });
  it('works out the app\'s periods', () => {
    expect(builderPeriod('week', '2026-12-22')).toEqual({ from: '2026-12-19', to: '2026-12-22' });
    expect(builderPeriod('lastmonth', '2026-03-31')).toEqual({ from: '2026-02-01', to: '2026-02-28' });
    expect(builderPeriod('year', '2026-12-22').from).toBe('2026-01-01');
  });
  it('names groups and writes values', () => {
    expect([keyName('leads', 'weekday', '6', null, t, false), keyName('leads', 'hour', '09', null, t, false), keyName('leads', 'week', '2026-12-21', null, t, false), keyName('leads', 'month', '2026-12', null, t, false)])
      .toEqual(['Sat', '09:00', 'Week of 21 Dec 2026', 'December 2026']);
    expect([keyName('leads', 'stage', 'x', { name: 'New', name_bn: 'নতুন' }, t, true), keyName('leads', 'stage', null, { name: '—' }, t, true), keyName('payments', 'detail', 'bKash', null, t, true)]).toEqual(['নতুন', '—', 'bKash']);
    expect([show(1234567, 'payments', 'sum'), show(3, 'payments', 'count'), show(12.5, 'leads', 'rate'), show(4, 'leads', 'median_days'), show(null, 'leads', 'count')]).toEqual(['৳12,34,567', '3', '12.5%', '4.0', '—']);
  });
  it('makes a grid of two groups', () => {
    const row = (k1: string, k2: string | null): Row => ({ k1, l1: null, k2, l2: null, n: 1, v: 1, pn: null, pv: null });
    const g = gridOf([row('a', 'x'), row('a', null), row('b', 'x')])!;
    expect([g.rows, g.cols, g.at.has('b|')]).toEqual([['a', 'b'], ['x', ''], false]);
    expect(gridOf([row('a', 'x'), row('a', 'y')], 1)).toBeNull();
  });

  it('keeps the event filter for every source', () => {
    const c = configFrom({ source: 'calls', filters: { event_ids: ['e1', 'e2'] } });
    expect(c.filters.event_ids).toEqual(['e1', 'e2']);
    expect(filterCount(c.filters)).toBe(2);
  });
});
