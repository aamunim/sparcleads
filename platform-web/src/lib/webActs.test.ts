import { describe, expect, it } from 'vitest';
import { actFrom, isPaperPath, outcome, readyStage, safeBack, zonedIso } from './webActs';

const id = (n: number) => `00000000-0000-4000-8000-00000000000${n}`;
const act = (f: Record<string, string>, ids = [id(1)]) => actFrom({ get: (k) => f[k] ?? '', ids, timeZone: 'Asia/Dhaka' });

describe('a time on the institution\'s clock', () => {
  it('is the same moment everywhere', () => {
    expect(zonedIso('2026-12-24T10:30', 'Asia/Dhaka')).toBe('2026-12-24T04:30:00.000Z');
    expect(zonedIso('2026-07-01T09:00', 'Europe/London')).toBe('2026-07-01T08:00:00.000Z');
    expect(zonedIso('2026-01-01T00:00', 'America/New_York')).toBe('2026-01-01T05:00:00.000Z');
    expect(zonedIso('tomorrow', 'Asia/Dhaka')).toBeNull();
  });
});

describe('a form becomes one call', () => {
  it('for one lead', () => {
    expect(act({ do: 'note', note: ' Hello ' })).toMatchObject({ fn: 'add_lead_note', args: { p_ids: [id(1)], p_text: 'Hello' }, bulk: false });
    expect(act({ do: 'call', due: '2026-12-24T10:30' })).toMatchObject({ fn: 'schedule_follow_up', args: { p_due_at: '2026-12-24T04:30:00.000Z', p_note: null } });
    expect(act({ do: 'stage', value: id(5), note: 'x' })).toMatchObject({ fn: 'move_lead_stage', args: { p_lead_id: id(1), p_stage_id: id(5), p_note: 'x', p_due_at: null } });
    expect(act({ do: 'lost', reason: id(6), went: ' Other school ' })).toMatchObject({ fn: 'mark_lost', args: { p_reason_id: id(6), p_sub_reason_id: null, p_competitor_text: 'Other school', p_revive_at: null } });
    expect(act({ do: 'reopen' })).toMatchObject({ fn: 'reopen_lead', args: { p_stage_id: null } });
    expect(act({ do: 'star', value: '1' })).toMatchObject({ fn: 'star_lead', args: { p_on: true } });
    expect(act({ do: 'rating', value: '' })).toMatchObject({ args: { p_rating: null } });
  });
  it('for several leads', () => {
    const two = [id(1), id(2)];
    expect(act({ do: 'stage', value: id(5) }, two)).toMatchObject({ fn: 'bulk_move_lead_stage', args: { p_ids: two }, bulk: true });
    expect(act({ do: 'rating', value: 'none', bulk: '1' })).toMatchObject({ args: { p_rating: null }, bulk: true });
    expect(act({ do: 'tag_remove', value: id(7) }, two)).toMatchObject({ args: { p_add: [], p_remove: [id(7)] } });
    expect(act({ do: 'give', value: id(8) }, two)).toMatchObject({ fn: 'hand_over_leads', args: { p_lead_ids: two, p_to: id(8) } });
  });
  it('or says what is missing', () => {
    for (const f of [{}, { do: 'note', note: '  ' }, { do: 'call' }, { do: 'call', due: 'x' }, { do: 'stage' }, { do: 'stage', value: id(5), due: 'x' }, { do: 'give' }, { do: 'tag_add' }, { do: 'lost' }, { do: 'delete' }]) {
      expect(act(f as Record<string, string>)).toHaveProperty('error');
    }
    expect(act({ do: 'note', note: 'x' }, [])).toEqual({ error: 'Tick at least one lead.' });
  });
});

describe('answers and addresses', () => {
  it('counts what changed', () => {
    expect(outcome({ done: 3, skipped: 1 })).toEqual({ done: 3, skipped: 1, error: null });
    expect(outcome({ done: 0, skipped: 2, error: 'Lead not found.' })).toEqual({ done: 0, skipped: 2, error: 'Lead not found.' });
    expect(outcome({ done: 1, skipped: [{ reason: 'courses', message: 'M' }, {}] })).toEqual({ done: 1, skipped: 2, error: 'M' });
    expect(outcome(null)).toEqual({ done: 0, skipped: 0, error: null });
  });
  it('goes back only to the leads and students pages', () => {
    expect(safeBack('/app/leads?chip=mine&lead=x')).toBe('/app/leads?chip=mine&lead=x');
    expect(safeBack(`/app/leads/${id(1)}`)).toBe(`/app/leads/${id(1)}`);
    expect(safeBack('/app/students?chip=mine')).toBe('/app/students?chip=mine');
    for (const bad of ['//evil.example', 'https://evil.example/app/leads', '/app/leads/../../console', '/app/leadsx', '']) expect(safeBack(bad)).toBe('/app/leads');
  });
});

describe('papers', () => {
  it('are ticked, described, handed back and checked', () => {
    expect(act({ do: 'paper', paper: id(3), value: 'received', copy: 'original', kept: ' Shelf 1 ', note: '' })).toMatchObject({
      fn: 'set_lead_paper', args: { p_lead_id: id(1), p_paper_id: id(3), p_row: { status: 'received', copy_type: 'original', kept_at: 'Shelf 1', note: null } },
    });
    expect(act({ do: 'paper', paper: id(3), value: '' })).toMatchObject({ args: { p_row: { status: null } } });
    expect(act({ do: 'paper_back', paper: id(3), value: '1' })).toMatchObject({ fn: 'set_paper_returned', args: { p_returned: true } });
    expect(act({ do: 'paper_place', kept: ' ' })).toMatchObject({ fn: 'set_paper_folder', args: { p_kept_at: null } });
    expect(act({ do: 'paper_file', file: id(4), value: '1', note: 'x' })).toMatchObject({ fn: 'paper_file_review', args: { p_id: id(4), p_accept: true, p_reason: null } });
    expect(act({ do: 'paper_file', file: id(4), value: '0' })).toEqual({ error: 'Say what is wrong, so that the applicant can fix it.' });
  });
  it('tell when the last one is in', () => {
    expect(readyStage({ missing: 0, ready: { id: id(5), name: 'Ready', name_bn: null } })?.name).toBe('Ready');
    expect(readyStage({ missing: 1, ready: null })).toBeNull();
    expect(readyStage(null)).toBeNull();
  });
  it('open only from their own addresses', () => {
    expect(isPaperPath(`${id(1)}/${id(2)}/ab12-cd.pdf`)).toBe(true);
    for (const bad of ['', `${id(1)}/../x.pdf`, `${id(1)}/${id(2)}/a/b.pdf`, `../${id(1)}/${id(2)}/a.pdf`, `${id(1)}/${id(2)}/a.pdf?x=1`]) expect(isPaperPath(bad)).toBe(false);
  });
});
