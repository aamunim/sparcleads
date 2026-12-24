import { readdirSync, readFileSync, statSync } from 'node:fs';
import { join } from 'node:path';
import { describe, expect, it } from 'vitest';
import { STATUS_LABEL, TOPIC_KIND, TOPIC_STATUS, PLAN_METERS } from './console';
import { BN } from './consoleBn';
import { ERRORS_BN } from './consoleErrorsBn';
import { WEB_BN } from './webBn';
import { CODE_ERROR, NEXT_CALLS, WEB_NAV } from './web';
import { MORE } from './webLeadFilters';
import { CHIPS, COLUMNS, OUTCOME, RATING, SORTS } from './webLeads';
import { BUILDER_PERIODS, dims, measures, SOURCES, STATUS } from './webBuilder';
import { DEEDS, METRICS, SPANS_B } from './webCompare';
import { PERIODS, WEEK } from './webReports';
import { STUDENT_CHIPS, STUDENT_SORTS } from './webStudents';
import { asLang, errorBn, makeT, translate } from './consoleText';
import { INSTITUTION_TABS, INSTITUTION_VIEWS, NAV, attentionItems, greeting } from './consoleUi';

function files(dir: string): string[] {
  return readdirSync(dir).flatMap((f) => {
    const p = join(dir, f);
    return statSync(p).isDirectory() ? files(p) : /\.tsx?$/.test(f) && !f.includes('.test.') ? [p] : [];
  });
}

describe('the console in Bangla', () => {
  it('has every text that the pages ask for', () => {
    const src = [...files('src/app/console'), ...files('src/components/console'), 'src/lib/consoleUi.ts',
      ...files('src/app/app'), ...files('src/components/web')];
    const missing = new Set<string>();
    let seen = 0;
    for (const f of src) {
      for (const m of readFileSync(f, 'utf8').matchAll(/(?<![\w.])tr?\('((?:[^'\\]|\\.)*)'/g)) {
        const key = m[1].replace(/\\(.)/g, '$1');
        seen += 1;
        if (!(key in BN) && !(key in WEB_BN)) missing.add(key);
      }
    }
    // what the lead forms answer with
    for (const m of readFileSync('src/lib/webActs.ts', 'utf8').matchAll(/(?:error|done|\?|:)[: ]+'([A-Z][^']+\.)'/g)) if (!(m[1] in BN) && !(m[1] in WEB_BN) && !errorBn(m[1])) missing.add(m[1]);
    expect(seen).toBeGreaterThan(600);
    expect([...missing]).toEqual([]);
  });

  it('has the texts that come from lists', () => {
    const lists = [
      ...Object.values(STATUS_LABEL), ...Object.values(TOPIC_KIND), ...Object.values(TOPIC_STATUS), ...PLAN_METERS,
      ...INSTITUTION_TABS.map((x) => x.label), ...INSTITUTION_VIEWS.map((x) => x.label), ...NAV.flatMap((g) => [g.title, ...g.items.map((i) => i.label)]),
      greeting(),
      ...Object.values(CODE_ERROR), ...NEXT_CALLS.map((x) => x.label), ...WEB_NAV.flatMap((g) => [g.title, ...g.items.map((i) => i.label)]),
      ...[...PERIODS, ...WEEK, ...STUDENT_CHIPS, ...STUDENT_SORTS, ...CHIPS, ...COLUMNS, ...MORE, ...SORTS, ...Object.values(RATING)].map((x) => x.label), ...MORE.flatMap((f) => (f.choices ?? []).map((c) => c[1])), ...Object.values(OUTCOME),
      ...Object.values({ ...METRICS, ...SPANS_B, ...DEEDS }), 'Per day', 'Per working day',
      ...SOURCES.flatMap((x) => [x.label, ...measures(x.key).map((m) => m.label), ...dims(x.key, [], true, false).map((d) => d.label)]), ...BUILDER_PERIODS.map((x) => x.label), ...Object.values(STATUS),
    ];
    expect(lists.filter((x) => !(x in BN) && !(x in WEB_BN))).toEqual([]);
    expect(Object.keys(WEB_BN).filter((x) => x in BN)).toEqual([]);
  });

  it('keeps every value of a text', () => {
    const slots = (s: string) => [...s.matchAll(/\{\d\}/g)].map((m) => m[0]).sort().join();
    const plural = ['{0} day{1} of trial left', '{0} thing{1} need you today']; // Bangla has no plural "s"
    expect(Object.entries({ ...BN, ...WEB_BN }).filter(([en, bn]) => slots(en) !== slots(bn) && !plural.includes(en)).map(([en]) => en)).toEqual([]);
  });

  it('fills in values and falls back to English', () => {
    expect(translate('bn', 'paid {0}', '1 Jan')).toBe('পরিশোধ 1 Jan');
    expect(translate('en', 'paid {0}', '1 Jan')).toBe('paid 1 Jan');
    expect(translate('bn', 'not in the list')).toBe('not in the list');
    expect([translate('en', 'high_school'), translate('bn', 'high_school'), translate('en', 'a_b {0}', 1)]).toEqual(['high school', 'হাই স্কুল', 'a_b 1']);
    expect([asLang('bn'), asLang('xx'), asLang(undefined)]).toEqual(['bn', 'en', 'en']);
  });

  it('counts in both languages', () => {
    const one = (t?: ReturnType<typeof makeT>) => attentionItems({ pastDue: 3 }, new Date(), t)[0].title;
    expect(one()).toBe('3 institutions past due');
    expect(one(makeT('bn'))).toBe('3 প্রতিষ্ঠান বকেয়ায়');
  });

  it('puts the values of an error in the Bangla sentence', () => {
    expect(errorBn('Not enough sms credit (needs 40, have 3).')).toBe('sms ক্রেডিট কম আছে (লাগবে 40, আছে 3)।');
    expect(errorBn('At most ৳1,250.00 can be refunded.')).toBe('সর্বোচ্চ ৳1,250.00 ফেরত দেওয়া যাবে।');
    expect(errorBn('duplicate key value violates unique constraint "x"')).toBeNull();
    expect(translate('bn', 'Give a reason.')).toBe('একটা কারণ দিন।');
    expect(translate('en', 'Give a reason.')).toBe('Give a reason.');
    // the send address has {number} of its own, which is not a value
    expect(errorBn(ERRORS_BN.find(([en]) => en.includes('{number}'))![0])).toContain('{message}');
  });

  it('has every error that the console\'s functions can answer with', () => {
    const dir = '../supabase/migrations';
    const defs = new Map<string, string>();
    for (const f of readdirSync(dir).sort()) {
      if (!f.endsWith('.sql')) continue;
      for (const m of readFileSync(join(dir, f), 'utf8').matchAll(/^create (?:or replace )?function (?:public|private)\.(\w+)\([\s\S]*?\n\$\$;/gm)) defs.set(m[1], m[0]);
    }
    const src = [...files('src/app/console'), ...files('src/components/console'), ...files('src/app/app'), ...files('src/components/web'), 'src/lib/webSession.ts', 'src/lib/webLookups.ts', 'src/lib/webActs.ts', 'src/lib/webFormData.ts'].map((f) => readFileSync(f, 'utf8')).join('\n');
    const queue = [...new Set([...src.matchAll(/(?:rpc\(|fn: )'(\w+)'/g)].map((m) => m[1]))].filter((n) => defs.has(n));
    expect(queue.length).toBeGreaterThan(60);
    const seen = new Set<string>();
    const missing = new Set<string>();
    const left = new Set(['Unknown notification kind: %']); // a mistake in our own code, not in what a person did
    while (queue.length) {
      const name = queue.pop()!;
      if (seen.has(name)) continue;
      seen.add(name);
      const body = defs.get(name)!;
      for (const m of body.matchAll(/(?:private|public)\.(\w+)\s*\(/g)) if (defs.has(m[1])) queue.push(m[1]);
      for (const m of body.matchAll(/raise exception\s+'((?:[^']|\'\')*)'/g)) {
        const text = m[1].replace(/\'\'/g, "'");
        // "%" is a value, "%%" a percent sign
        if (!left.has(text) && errorBn(text.replace(/%%|%/g, (x) => (x === '%%' ? '%' : '7'))) === null) missing.add(`${name}: ${text}`);
      }
    }
    expect([...missing]).toEqual([]);
  });

  it('calls only functions that the database has', () => {
    const types = readFileSync('src/lib/database.types.ts', 'utf8');
    const src = [...files('src/app/app'), ...files('src/components/web'), 'src/lib/webSession.ts', 'src/lib/webLookups.ts', 'src/lib/webActs.ts', 'src/lib/webFormData.ts'].map((f) => readFileSync(f, 'utf8')).join('\n');
    const names = [...new Set([...src.matchAll(/(?:rpc\(|fn: )'(\w+)'/g)].map((m) => m[1]))];
    expect(names.length).toBeGreaterThan(15);
    expect(names.filter((n) => !types.includes(`"${n}":`))).toEqual([]);
  });

  it('names the institutions behind an item', () => {
    const items = attentionItems({
      smsFailed: 4, smsFailedOf: [{ id: 'a', name: 'Asha School', n: 4 }],
      creditsLow: [{ id: 'b', name: 'Bina College', kind: 'sms', left: 0 }, { id: 'b', name: 'Bina College', kind: 'ai', left: 5 }],
    });
    expect(items.map((x) => x.key)).toEqual(['credits', 'sms']);
    expect(items[0]).toMatchObject({ title: '1 institution low on credit', tone: 'danger', detail: '1 with none left, so their SMS or AI waits' });
    expect(items[0].links).toEqual([
      { label: 'Bina College (SMS 0)', href: '/console/institutions/b?tab=credits' }, { label: 'Bina College (AI 5)', href: '/console/institutions/b?tab=credits' }]);
    expect(items[1].links).toEqual([{ label: 'Asha School (4)', href: '/console/institutions/a?tab=credits' }]);
    expect(attentionItems({ creditsLow: [{ id: 'b', name: 'B', kind: 'ai', left: 5 }] })[0].tone).toBe('warn');
  });
});
