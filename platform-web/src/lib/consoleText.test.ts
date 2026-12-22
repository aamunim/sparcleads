import { readdirSync, readFileSync, statSync } from 'node:fs';
import { join } from 'node:path';
import { describe, expect, it } from 'vitest';
import { STATUS_LABEL, TOPIC_KIND, TOPIC_STATUS, PLAN_METERS } from './console';
import { BN } from './consoleBn';
import { asLang, makeT, translate } from './consoleText';
import { INSTITUTION_TABS, INSTITUTION_VIEWS, NAV, attentionItems, greeting } from './consoleUi';

function files(dir: string): string[] {
  return readdirSync(dir).flatMap((f) => {
    const p = join(dir, f);
    return statSync(p).isDirectory() ? files(p) : /\.tsx?$/.test(f) && !f.includes('.test.') ? [p] : [];
  });
}

describe('the console in Bangla', () => {
  it('has every text that the pages ask for', () => {
    const src = [...files('src/app/console'), ...files('src/components/console'), 'src/lib/consoleUi.ts'];
    const missing = new Set<string>();
    let seen = 0;
    for (const f of src) {
      for (const m of readFileSync(f, 'utf8').matchAll(/(?<![\w.])tr?\('((?:[^'\\]|\\.)*)'/g)) {
        const key = m[1].replace(/\\(.)/g, '$1');
        seen += 1;
        if (!(key in BN)) missing.add(key);
      }
    }
    expect(seen).toBeGreaterThan(600);
    expect([...missing]).toEqual([]);
  });

  it('has the texts that come from lists', () => {
    const lists = [
      ...Object.values(STATUS_LABEL), ...Object.values(TOPIC_KIND), ...Object.values(TOPIC_STATUS), ...PLAN_METERS,
      ...INSTITUTION_TABS.map((x) => x.label), ...INSTITUTION_VIEWS.map((x) => x.label), ...NAV.flatMap((g) => [g.title, ...g.items.map((i) => i.label)]),
      greeting(),
    ];
    expect(lists.filter((x) => !(x in BN))).toEqual([]);
  });

  it('keeps every value of a text', () => {
    const slots = (s: string) => [...s.matchAll(/\{\d\}/g)].map((m) => m[0]).sort().join();
    const plural = ['{0} day{1} of trial left', '{0} thing{1} need you today']; // Bangla has no plural "s"
    expect(Object.entries(BN).filter(([en, bn]) => slots(en) !== slots(bn) && !plural.includes(en)).map(([en]) => en)).toEqual([]);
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
});
