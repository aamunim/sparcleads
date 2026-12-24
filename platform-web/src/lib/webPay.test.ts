import { describe, expect, it } from 'vitest';
import { rulesFrom, type FieldDef } from './webForm';
import { canPay, money, payCourses, payProblems, payRow, readPay, type PayInfo } from './webPay';

const talk = { course_id: 'c1', course: 'Science', course_bn: null, status: 'open', paid: 500, numbers: { final: 10500 } };
const info: PayInfo = {
  enabled: true, can_take: true, stage_kind: 'open', methods: [{ name: 'Cash', txn: false }, { name: 'bKash', txn: true }], college_receipt: 'optional', backdate_days: 7,
  courses: [{ id: 'c1', name: 'Science', name_bn: null, total: 10500, mine: true }, { id: 'c2', name: 'Arts', name_bn: null, total: 8000, mine: false }], negotiations: [talk],
};
const none = rulesFrom(null);
const v = (x: object) => readPay({ course_id: 'c1', amount: '500', method: 'Cash', ...x });
const slip: FieldDef = { id: 'x', key: 'slip', type: 'integer', label_en: 'Slip', label_bn: 'স্লিপ', help_en: null, help_bn: null, config: { required: true }, sort: 1, archived: false };

describe('taking a payment', () => {
  it('reads money as people write it', () => {
    expect([money('১২,৫০০'), money('12500.50'), money('৳ 500')]).toEqual([12500, 12500.5, 500]);
    for (const x of ['', 'abc', '-5', '1.234', '1e5', '99999999999']) expect(money(x)).toBeNull();
  });
  it('knows what each course still owes', () => {
    expect(payCourses(info).map((c) => [c.id, c.due])).toEqual([['c1', 10000], ['c2', 8000]]);
    expect(payCourses({ ...info, stage_kind: 'won' }).map((c) => c.id)).toEqual(['c1']);
    expect(canPay(info)).toBe(true);
    expect(canPay({ ...info, stage_kind: 'lost' })).toBe(false);
    expect(canPay({ ...info, can_take: false })).toBe(false);
    expect(canPay({ ...info, courses: [], negotiations: [] })).toBe(false);
  });
  it('asks an own field for the chosen way to pay only', () => {
    const r = rulesFrom({ sections: [{ fields: [{ key: 'slip', show_if: { key: 'method', values: ['Cash', 'Bank, main'] } }] }] });
    expect(payProblems(v({}), info, r, [slip])).toEqual({ 'custom.slip': 'Fill this in.' });
    expect(payProblems(v({ method: 'bKash', txn_id: 'T1' }), info, r, [slip])).toEqual({});
  });
  it('says what is wrong', () => {
    expect(payProblems(v({}), info, none, [])).toEqual({});
    expect(payProblems(v({ amount: '10001' }), info, none, [])).toEqual({ amount: 'This is more than what is due.' });
    expect(payProblems(v({ amount: '0' }), info, none, [])).toHaveProperty('amount');
    expect(payProblems(v({ method: 'bKash' }), info, none, [])).toEqual({ txn_id: 'Write the transaction ID.' });
    expect(Object.keys(payProblems(readPay({}), { ...info, college_receipt: 'required' }, none, [slip])).sort()).toEqual(['amount', 'college_receipt_no', 'course', 'custom.slip', 'method']);
    expect(payProblems(v({}), info, rulesFrom({ sections: [{ fields: [{ key: 'note', required: true }] }] }), [])).toEqual({ note: 'Fill this in.' });
  });
  it('makes one row, with its request id', () => {
    expect(payRow(v({ txn_id: 'left over', note: ' first part ' }), info, none, [], 'Asia/Dhaka', 'r1')).toEqual({ request_id: 'r1', course_id: 'c1', amount: 500, method: 'Cash', note: 'first part' });
    expect(payRow(v({ method: 'bKash', txn_id: ' 9XY ', paid_at: '2026-12-22T10:30', college_receipt_no: '77', custom: { slip: '১২' } }), info, none, [slip], 'Asia/Dhaka', 'r1'))
      .toMatchObject({ txn_id: '9XY', paid_at: '2026-12-22T04:30:00.000Z', college_receipt_no: '77', custom: { slip: 12 } });
    expect(payRow(v({ college_receipt_no: '77' }), { ...info, college_receipt: 'hide' }, none, [], 'Asia/Dhaka', 'r1')).not.toHaveProperty('college_receipt_no');
  });
});
