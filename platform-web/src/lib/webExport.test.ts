import { readFileSync } from 'node:fs';
import { describe, expect, it } from 'vitest';
import { EXPORT_HEADER, exportFilters, toCsv } from './webExport';

describe('the leads as a file', () => {
  it('has the app\'s columns', () => {
    const kt = readFileSync('../android/feature-leads/src/main/kotlin/com/sparcleads/atracker/feature/leads/ImportExportScreens.kt', 'utf8');
    const list = /EXPORT_HEADER = listOf\(([\s\S]*?)\n\)/.exec(kt)![1];
    expect(EXPORT_HEADER).toEqual([...list.matchAll(/"([^"]+)"/g)].map((m) => m[1]));
  });
  it('is safe to open in a spreadsheet', () => {
    expect(toCsv([['নাম', 'a,b', 'say "hi"', null], ['=1+1', '+8801300000001', '01300000001', '-x', '@me', '-5', '\t=1']]))
      .toBe('\uFEFFনাম,"a,b","say ""hi""",\r\n\'=1+1,+8801300000001,"01300000001",\'-x,\'@me,-5,\'\t=1\r\n');
  });
  it('asks for every page of what is shown', () => {
    expect(exportFilters({ chip: 'late', page: '3', rating: 'hot', q: ' Rahim ', lead: 'x' }, 'me', null)).toEqual({ list: { next_call: 'overdue', ratings: ['hot'], q: 'Rahim' } });
    expect(exportFilters({}, 'me', { id: 'v', name: 'V', filters: { ratings: ['cold'] }, sort: 'name', chip: false })).toEqual({ list: { ratings: ['cold'] } });
  });
});
