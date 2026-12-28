import { describe, expect, it } from 'vitest';
import {
  activeNav, attentionItems, currentView, greeting, healthTone, initials, institutionBack, institutionTab, invoiceTone,
  matchNav, meterLevel, sparkPoints, statusTone, taka, trend,
} from './consoleUi';

describe('tones', () => {
  it('maps statuses', () => {
    expect(statusTone('active')).toBe('ok');
    expect(statusTone('past_due')).toBe('danger');
    expect(statusTone('weird')).toBe('neutral');
  });
  it('marks overdue invoices red', () => {
    const now = new Date('2026-12-06T00:00:00Z');
    expect(invoiceTone('open', '2026-12-01T00:00:00Z', now)).toBe('danger');
    expect(invoiceTone('open', '2026-12-10T00:00:00Z', now)).toBe('info');
    expect(invoiceTone('paid', null, now)).toBe('ok');
  });
  it('grades health and meters', () => {
    expect(healthTone(80)).toBe('ok');
    expect(healthTone(50)).toBe('warn');
    expect(healthTone(10)).toBe('danger');
    expect(meterLevel(96, 100)).toEqual({ pct: 96, tone: 'danger' });
    expect(meterLevel(5, null)).toEqual({ pct: 0, tone: 'ok' });
    expect(meterLevel(200, 100).pct).toBe(100);
  });
});

describe('text helpers', () => {
  it('makes initials', () => {
    expect(initials('Green Valley School')).toBe('GV');
    expect(initials('Udvash')).toBe('UD');
    expect(initials('আলো কোচিং')).toBe('আক');
  });
  it('formats taka and trends', () => {
    expect(taka(482500)).toBe('৳4,82,500');
    expect(trend(110, 100)).toEqual({ text: '+10 %', dir: 'up' });
    expect(trend(97, 100)).toEqual({ text: '−3 %', dir: 'down' });
    expect(trend(5, 0)).toBeNull();
    expect(trend(5, null)).toBeNull();
  });
  it('greets in Dhaka time', () => {
    expect(greeting(new Date('2026-12-06T03:00:00Z'))).toBe('Good morning'); // 09:00 Dhaka
    expect(greeting(new Date('2026-12-06T08:00:00Z'))).toBe('Good afternoon'); // 14:00
    expect(greeting(new Date('2026-12-06T14:00:00Z'))).toBe('Good evening'); // 20:00
  });
});

describe('sparkPoints', () => {
  it('spans the box', () => {
    const pts = sparkPoints([0, 5, 10], 100, 20, 0).split(' ');
    expect(pts[0]).toBe('0,20');
    expect(pts[2]).toBe('100,0');
  });
  it('draws a flat line for equal values and nothing for none', () => {
    expect(sparkPoints([3, 3], 100, 20)).toBe('0,10 100,10');
    expect(sparkPoints([])).toBe('');
  });
});

describe('navigation', () => {
  it('finds the active item', () => {
    expect(activeNav('/console')).toBe('/console');
    expect(activeNav('/console/institutions/abc')).toBe('/console');
    expect(activeNav('/console/support/123')).toBe('/console/support');
    expect(activeNav('/console/billing')).toBe('/console/billing');
    expect(activeNav('/elsewhere')).toBeNull();
  });
  it('matches pages by label and keywords', () => {
    expect(matchNav('coupon').map((i) => i.href)).toEqual(['/console/billing']);
    expect(matchNav('').length).toBeGreaterThan(10);
  });
});

describe('institution tabs', () => {
  it('keeps known tabs only', () => {
    expect(institutionTab('credits')).toBe('credits');
    expect(institutionTab('nope')).toBe('overview');
    expect(institutionTab(undefined)).toBe('overview');
  });
  it('sends actions back to their tab', () => {
    const f = new FormData();
    f.set('tab', 'credits');
    expect(institutionBack('id-1', f, 'Saved.')).toBe('/console/institutions/id-1?tab=credits&msg=Saved.');
    expect(institutionBack('id-1', null, 'Done', 'pack')).toBe('/console/institutions/id-1?pack=Done');
    const bad = new FormData();
    bad.set('tab', '../x');
    expect(institutionBack('id-1', bad, 'x')).toBe('/console/institutions/id-1?msg=x');
  });
  it('recognises saved views', () => {
    expect(currentView({})).toBe('all');
    expect(currentView({ trial: '1', page: '2' })).toBe('trials');
    expect(currentView({ trial: '1', status: 'trial' })).toBeNull();
    expect(currentView({ q: 'green', status: 'past_due' })).toBe('past_due');
  });
});

describe('attentionItems', () => {
  const now = new Date('2026-12-06T00:00:00Z');
  it('is empty when nothing needs a person', () => {
    expect(attentionItems({ overdue: { count: 0, total: 0 }, deletes: [], cronFailures: [] }, now)).toEqual([]);
  });
  it('orders by urgency and skips my own delete requests', () => {
    const items = attentionItems({
      trialsEnding: 5,
      overdue: { count: 3, total: 21400 },
      supportUnread: 1,
      deletes: [
        { institution: 'Mine', mine: true, expires_at: '2026-12-07T00:00:00Z' },
        { institution: 'Pathshala', mine: false, expires_at: '2026-12-07T07:00:00Z' },
      ],
      cronFailures: [{ job: 'sms-tick', failures: 2 }],
    }, now);
    expect(items.map((i) => i.key)).toEqual(['deletes', 'overdue', 'support', 'trials', 'cron']);
    expect(items[0].title).toBe('1 delete request waiting for a second admin');
    expect(items[0].detail).toContain('Pathshala');
    expect(items[0].detail).toContain('31 h');
    expect(items[1].detail).toContain('৳21,400');
    expect(items[2].title).toBe('1 unread support message');
    expect(items[4].detail).toBe('sms-tick × 2');
  });
  it('names whom a background job skipped', () => {
    const [x] = attentionItems({ tickErrors: [
      { job: 'credit_tick', id: 'a', name: 'Asha School', n: 12 }, { job: 'credit_tick', id: null, name: null, n: 1 },
    ] }, now);
    expect(x).toMatchObject({ key: 'ticks', title: '1 scheduled job skipped someone', detail: 'credit_tick' });
    expect(x.links).toEqual([{ label: 'Asha School · credit_tick (12)', href: '/console/institutions/a?tab=support' }]);
  });
});
