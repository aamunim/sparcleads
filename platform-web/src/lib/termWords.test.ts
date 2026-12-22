import { readFileSync } from 'node:fs';
import { describe, expect, it } from 'vitest';
import { makeT } from './consoleText';
import { replacer, TERM_DEFAULTS, wordsFrom } from './termWords';

const t = (en: string, en_plural: string | null, bn: string, overridden = true) => ({ en, en_plural, bn, overridden });
const words = wordsFrom({
  'term.lead': t('Student', 'Students', 'ছাত্র'), 'term.student': t('Learner', 'Learners', 'শিক্ষার্থী'),
  'term.roll': t('ID', 'IDs', 'আইডি'), 'term.course': t('Course', 'Courses', 'কোর্স', false),
});
const r = replacer(words);

describe('renamed words', () => { // the same cases as TermWordsTest.kt
  it('keep case and plural in English', () => {
    expect(r('Add lead')).toBe('Add student');
    expect(r('LEADS today')).toBe('STUDENTS today');
    expect(r('3 Leads, no Student yet')).toBe('3 Students, no Learner yet');
    expect(r('Leadership')).toBe('Leadership');
    expect(r('Team lead')).toBe('Team lead');
  });
  it('keep endings and the start of a word in Bangla', () => {
    expect(r('নতুন লিডের তালিকা')).toBe('নতুন ছাত্রের তালিকা');
    expect(r('টিম লিডার')).toBe('টিম লিডার');
    expect(r('কন্ট্রোল প্যানেল')).toBe('কন্ট্রোল প্যানেল');
    expect(r('রোল নম্বর')).toBe('আইডি নম্বর');
  });
  it('are none when nothing was renamed', () => {
    expect(wordsFrom({ 'term.lead': t('Lead', 'Leads', 'লিড') })).toBeNull();
    expect(wordsFrom({ 'term.lead': t('Student', 'Students', 'ছাত্র', false) })).toBeNull();
    expect(wordsFrom(null)).toBeNull();
  });
  it('change our texts, not the names put into them', () => {
    expect(makeT('en', words)('{0} leads', 'Lead Street')).toBe('Lead Street students');
    expect(makeT('bn', words)('Add a lead')).toBe('ছাত্র যোগ করুন');
    expect(makeT('bn')('Add a lead')).toBe('লিড যোগ করুন');
  });
  it('start from the app\'s own words', () => {
    const kt = readFileSync('../android/core-model/src/main/kotlin/com/sparcleads/atracker/core/model/TermWords.kt', 'utf8');
    const app = Object.fromEntries([...kt.matchAll(/"(term\.\w+)" to Word\("([^"]+)", "([^"]+)", "([^"]+)"\)/g)].map((m) => [m[1], [m[2], m[3], m[4]]]));
    expect(TERM_DEFAULTS).toEqual(app);
  });
});

describe('the look', () => {
  it('has the same dark colours by choice as by the computer\'s setting', () => {
    const css = readFileSync('src/app/console/console.css', 'utf8');
    const vars = (start: string) => { const i = css.indexOf(start); expect(i).toBeGreaterThan(-1); return [...css.slice(i, css.indexOf('}', i)).matchAll(/--c-[\w-]+: [^;]+/g)].map((m) => m[0]); };
    const auto = vars('.console:not([data-theme=light]) {');
    expect(auto.length).toBeGreaterThan(25);
    expect(vars('.console[data-theme=dark] {')).toEqual(auto);
  });
});
