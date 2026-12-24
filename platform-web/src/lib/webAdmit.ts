import { customToSave, EMPTY, isHidden, isRequired, ownProblems, type FieldDef, type Rules } from './webForm';
import { zonedIso } from './webActs';

// Marking a lead admitted on the website (D348): what the form needs, what is wrong, and the call.

export type AdmitInfo = {
  can_mark: boolean; batch_required: boolean; allow_overbooking: boolean; id_mode: 'auto' | 'manual' | 'off'; papers_on_admit: 'block' | 'warn' | 'allow'; kept_ref: string | null;
  branch_id: string | null; show_batches: boolean; branches: { id: string; name: string }[] | null; year: { id: string; name: string; status: string } | null;
  courses: { id: string; name: string; name_bn: string | null; branch_id: string | null; interested: boolean }[];
};
export type Batch = { id: string; name: string; status: string; seat_capacity: number | null; taken: number; left: number | null; sections: { id: string; name: string; left: number | null }[] };
export type AdmitValues = { course_id: string; batch_id: string; section_id: string; admitted_at: string; student_ref: string; note: string; custom: Record<string, string> };

/** A closed batch never; a full one only where overbooking is allowed. Seats kept for others do not stop it, as in the database: one may be this lead's own. */
export const canChoose = (b: Batch, x: AdmitInfo): boolean => b.status !== 'closed' && (b.seat_capacity === null || b.taken < b.seat_capacity || x.allow_overbooking);

/** The classes of the lead's own branch and those of no branch first. */
export function admitCourses(x: AdmitInfo): AdmitInfo['courses'] {
  const near = (c: AdmitInfo['courses'][number]) => (!x.branches || !x.branch_id || !c.branch_id || c.branch_id === x.branch_id ? 0 : 1);
  return x.courses.map((c, i) => ({ c, i })).sort((a, b) => near(a.c) - near(b.c) || a.i - b.i).map(({ c }) => c);
}

export const own = (v: AdmitValues) => ({ ...EMPTY, custom: v.custom, courses: v.course_id ? [v.course_id] : [] });

export function admitProblems(v: AdmitValues, x: AdmitInfo, batches: Batch[], r: Rules, defs: FieldDef[]): Record<string, string> {
  const p: Record<string, string> = {};
  if (!x.courses.some((c) => c.id === v.course_id)) p.course = 'Choose a course.';
  const batch = batches.find((b) => b.id === v.batch_id);
  if (x.batch_required && !batch) p.batch = 'Choose a batch.';
  if (batch && !canChoose(batch, x)) p.batch = 'This batch is full or closed.';
  if (batch?.sections.length) {
    const section = batch.sections.find((s) => s.id === v.section_id);
    if (!section) p.section = 'Choose a section.'; else if (section.left === 0 && !x.allow_overbooking) p.section = 'This section is full.';
  }
  if (x.id_mode === 'manual' && !v.student_ref.trim() && !x.kept_ref) p.student_ref = 'Write the student ID.';
  if (!isHidden(r, 'note') && isRequired(r, 'note') && !v.note.trim()) p.note = 'Fill this in.';
  return { ...p, ...ownProblems(own(v), r, defs) };
}

/** `had`: the student's own values so far, kept where the form does not ask. */
export function admitArgs(lead: string, v: AdmitValues, x: AdmitInfo, batches: Batch[], r: Rules, defs: FieldDef[], had: Record<string, unknown>, timeZone: string): Record<string, unknown> {
  const batch = batches.find((b) => b.id === v.batch_id);
  const custom = defs.length ? customToSave(own(v), r, defs, had) : null;
  return {
    p_lead_id: lead, p_course_id: v.course_id, p_batch_id: batch?.id ?? null, p_section_id: batch?.sections.find((s) => s.id === v.section_id)?.id ?? null,
    p_admitted_at: (v.admitted_at && zonedIso(v.admitted_at, timeZone)) || null, p_student_ref: x.id_mode === 'off' ? null : v.student_ref.trim() || null, p_note: v.note.trim() || null,
    // sent even when unchanged, so that needed fields are checked by the database as well
    p_custom: defs.length ? custom ?? had : null,
  };
}

/** What the browser sent, made safe to read. */
export function readAdmit(x: unknown): AdmitValues {
  const o = (x && typeof x === 'object' ? x : {}) as Record<string, unknown>;
  const s = (k: string) => (typeof o[k] === 'string' ? (o[k] as string).slice(0, 1000) : '');
  return {
    course_id: s('course_id'), batch_id: s('batch_id'), section_id: s('section_id'), admitted_at: s('admitted_at'), student_ref: s('student_ref'), note: s('note'),
    custom: Object.fromEntries(Object.entries((o.custom ?? {}) as Record<string, unknown>).filter((e): e is [string, string] => typeof e[1] === 'string')),
  };
}
