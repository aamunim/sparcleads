import { describe, expect, it } from 'vitest';
import { admitArgs, admitCourses, admitProblems, canChoose, readAdmit, type AdmitInfo, type Batch } from './webAdmit';
import { rulesFrom, type FieldDef } from './webForm';

const course = (id: string, branch_id: string | null = null) => ({ id, name: id, name_bn: null, branch_id, interested: false });
const info: AdmitInfo = {
  can_mark: true, batch_required: true, allow_overbooking: false, id_mode: 'auto', papers_on_admit: 'warn', kept_ref: null, branch_id: 'b1', show_batches: true,
  branches: [{ id: 'b1', name: 'A' }, { id: 'b2', name: 'B' }], year: null, courses: [course('c1', 'b2'), course('c2', 'b1'), course('c3')],
};
const batch = (id: string, x: Partial<Batch> = {}): Batch => ({ id, name: id, status: 'open', seat_capacity: 40, taken: 35, left: 5, sections: [], ...x });
const batches = [batch('m'), batch('full', { taken: 40, left: 0 }), batch('shut', { status: 'closed' }), batch('s', { sections: [{ id: 's1', name: 'Rose', left: 3 }, { id: 's0', name: 'Lily', left: 0 }] })];
const none = rulesFrom(null);
const v = (x: object = {}) => readAdmit({ course_id: 'c1', batch_id: 'm', ...x });
const blood: FieldDef = { id: 'x', key: 'blood', type: 'text', label_en: 'Blood', label_bn: 'রক্ত', help_en: null, help_bn: null, config: { required: true }, sort: 1, archived: false };

describe('marking admitted', () => {
  it('puts the classes of the lead\'s branch first', () => {
    expect(admitCourses(info).map((c) => c.id)).toEqual(['c2', 'c3', 'c1']);
    expect(admitCourses({ ...info, branches: null }).map((c) => c.id)).toEqual(['c1', 'c2', 'c3']);
  });
  it('offers only batches with room', () => {
    expect(batches.map((b) => canChoose(b, info))).toEqual([true, false, false, true]);
    expect(canChoose(batches[1], { ...info, allow_overbooking: true })).toBe(true);
    expect(canChoose(batches[2], { ...info, allow_overbooking: true })).toBe(false);
    expect(canChoose(batch('kept', { taken: 38, left: 0 }), info)).toBe(true); // the kept seat may be this lead's
  });
  it('says what is wrong', () => {
    const p = (x: object, i: Partial<AdmitInfo> = {}, d: FieldDef[] = []) => admitProblems(v(x), { ...info, ...i }, batches, none, d);
    expect(p({})).toEqual({});
    expect(p({ course_id: 'zz', batch_id: '' })).toEqual({ course: 'Choose a course.', batch: 'Choose a batch.' });
    expect(p({ batch_id: '' }, { batch_required: false })).toEqual({});
    expect(p({ batch_id: 'full' })).toEqual({ batch: 'This batch is full or closed.' });
    expect(p({ batch_id: 's' })).toEqual({ section: 'Choose a section.' });
    expect(p({ batch_id: 's', section_id: 's0' })).toEqual({ section: 'This section is full.' });
    expect(p({}, { id_mode: 'manual' })).toEqual({ student_ref: 'Write the student ID.' });
    expect(p({}, { id_mode: 'manual', kept_ref: '26-001' })).toEqual({});
    expect(p({}, {}, [blood])).toEqual({ 'custom.blood': 'Fill this in.' });
  });
  it('asks an own field for the chosen class only', () => {
    const r = rulesFrom({ sections: [{ fields: [{ key: 'blood', show_if: { key: 'course', values: ['c1'] } }] }] });
    expect(admitProblems(v(), info, batches, r, [blood])).toEqual({ 'custom.blood': 'Fill this in.' });
    expect(admitProblems(v({ course_id: 'c2' }), info, batches, r, [blood])).toEqual({});
  });
  it('makes the call, keeping values the form does not ask', () => {
    expect(admitArgs('l', v({ batch_id: 's', section_id: 's1', admitted_at: '2026-12-22T10:00', student_ref: ' 26-9 ', custom: { blood: 'B+' } }), info, batches, none, [blood], { old: 1 }, 'Asia/Dhaka')).toEqual({
      p_lead_id: 'l', p_course_id: 'c1', p_batch_id: 's', p_section_id: 's1', p_admitted_at: '2026-12-22T04:00:00.000Z', p_student_ref: '26-9', p_note: null, p_custom: { old: 1, blood: 'B+' },
    });
    expect(admitArgs('l', v({ batch_id: 'gone', section_id: 's1', student_ref: 'x' }), { ...info, id_mode: 'off' }, batches, none, [], {}, 'Asia/Dhaka'))
      .toMatchObject({ p_batch_id: null, p_section_id: null, p_student_ref: null, p_custom: null });
  });
});
