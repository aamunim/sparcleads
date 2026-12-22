import { describe, expect, it } from 'vitest';
import { actFrom, safeBack } from './webActs';
import { canTalk, feeAct, talkCourses, waits, type FeeInfo } from './webFee';

const act = (o: Record<string, string>) => feeAct('l', (k) => o[k] ?? '');
const course = (id: string) => ({ id, name: id, name_bn: null, total: 1, mine: false });

describe('the fee talk', () => {
  it('is open for an open lead only', () => {
    const x = { enabled: true, can_use: true, can_edit: true, stage_kind: 'open', courses: [course('a'), course('b')], negotiations: [{ course_id: 'a' }] } as unknown as FeeInfo;
    expect([canTalk(x), canTalk({ ...x, stage_kind: 'won' }), canTalk({ ...x, can_edit: false }), canTalk({ ...x, can_use: false })]).toEqual([true, false, false, false]);
    expect(talkCourses(x).map((c) => c.id)).toEqual(['b']);
  });
  it('writes down what was said', () => {
    expect(act({ do: 'fee_say', talk: 'n', value: 'lead_asked', amount: '৩০,০০০', note: ' two parts ' })).toMatchObject({ fn: 'add_negotiation_event', args: { p_neg_id: 'n', p_kind: 'lead_asked', p_amount: 30000, p_note: 'two parts' } });
    expect(act({ do: 'fee_say', talk: 'n', value: 'offer', amount: 'lots' })).toEqual({ error: 'Write the amount.' });
    expect(act({ do: 'fee_say', talk: 'n', value: 'note', amount: '5' })).toEqual({ error: 'Please write the note.' });
  });
  it('asks for a discount', () => {
    expect(act({ do: 'fee_off', talk: 'n', amount: '10', unit: 'percent', fee: 'f', reason: 'Merit' })).toMatchObject({ fn: 'request_discount', args: { p_neg_id: 'n', p: { kind: 'percent', value: 10, fee_id: 'f', reason: 'Merit', note: null } } });
    expect(act({ do: 'fee_off', talk: 'n', amount: '0' })).toEqual({ error: 'Write the discount.' });
    expect(act({ do: 'fee_off', talk: 'n', amount: '150', unit: 'percent' })).toEqual({ error: 'A discount cannot be more than 100%.' });
    expect([waits({ status: 'pending' }), waits({ status: 'approved' }), waits(null)]).toEqual([true, false, false]);
  });
  it('is reached through the website\'s one action', () => {
    const go = (o: Record<string, string>) => actFrom({ get: (k) => o[k] ?? '', ids: ['l'], timeZone: 'Asia/Dhaka' });
    expect(go({ do: 'fee_answer', discount: 'd', value: '0', note: 'later' })).toMatchObject({ fn: 'decide_discount', args: { p_id: 'd', p_approve: false, p_note: 'later' } });
    expect(go({ do: 'fee_start' })).toEqual({ error: 'Choose a course.' });
    expect(go({ do: 'nothing' })).toEqual({ error: 'Choose what to do.' });
  });
  it('comes back to its own pages', () => {
    const lead = '/app/leads/00000000-0000-4000-8000-000000000001/fee';
    expect([safeBack(lead), safeBack('/app/discounts'), safeBack('/app/discounts/x')]).toEqual([lead, '/app/discounts', '/app/leads']);
  });
});
