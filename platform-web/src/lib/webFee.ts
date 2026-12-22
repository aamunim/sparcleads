import type { Act } from './webActs';

// The fee talk on the website (D349): what a lead's fee page shows and the calls its forms make.

export type Discount = {
  id: string; fee_name: string | null; kind: 'amount' | 'percent'; value: number; amount: number; percent_after: number; reason: string | null; note: string | null;
  status: 'pending' | 'approved' | 'rejected' | 'cancelled' | 'expired'; requested_by: string | null; requested_at: string; decided_by: string | null; decision_note: string | null;
  expires_at: string | null; can_cancel: boolean;
};
export type Said = { id: string; kind: 'quoted' | 'lead_asked' | 'offer' | 'note'; amount: number | null; note: string | null; by: string | null; at: string };
export type FeeTalk = {
  id: string; course_id: string; course: string; course_bn: string | null; status: string; paid: number; list_changed: boolean;
  numbers: { full: number; discount: number; final: number; items: { id: string | null; name: string; amount: number }[] }; discounts: Discount[]; events: Said[];
};
export type FeeInfo = {
  enabled: boolean; can_use: boolean; can_edit: boolean; can_change_final: boolean; limit: number; stage_kind: string; reasons: string[]; reason_required: boolean;
  courses: { id: string; name: string; name_bn: string | null; total: number; mine: boolean }[]; negotiations: FeeTalk[];
};
export type Concession = { id: string; label_en: string; label_bn: string | null; suggested: boolean; amount: number | null; problem: string | null; eligibility_note: string | null };

/** The fee may be talked about while the lead is open. */
export const canTalk = (x: Pick<FeeInfo, 'enabled' | 'can_use' | 'can_edit' | 'stage_kind'>): boolean => x.enabled && x.can_use && x.can_edit && x.stage_kind === 'open';
/** Courses with a fee list and no talk yet; the lead's own come first. */
export const talkCourses = (x: FeeInfo) => x.courses.filter((c) => !x.negotiations.some((n) => n.course_id === c.id));

/** "১২,৫০০" or "12500.50" as a number; null when it is not one. */
export function money(s: string): number | null {
  const v = s.replace(/[০-৯]/g, (d) => String('০১২৩৪৫৬৭৮৯'.indexOf(d))).replace(/[,\s৳]/g, '');
  return /^\d{1,9}(\.\d{1,2})?$/.test(v) ? Number(v) : null;
}

const SAID = ['quoted', 'lead_asked', 'offer', 'note'];

/** The call of a fee form; null when the form is about something else. */
export function feeAct(id: string, get: (k: string) => string): Act | { error: string } | null {
  const note = get('note').trim() || null;
  switch (get('do')) {
    case 'fee_start':
      return get('value') ? { fn: 'start_negotiation', args: { p_lead_id: id, p_course_id: get('value') }, done: 'Fee talk started.', bulk: false } : { error: 'Choose a course.' };
    case 'fee_say': {
      const kind = SAID.includes(get('value')) ? get('value') : 'note';
      const amount = kind === 'note' ? null : money(get('amount'));
      if (kind === 'note' ? !note : amount === null) return { error: kind === 'note' ? 'Please write the note.' : 'Write the amount.' };
      return { fn: 'add_negotiation_event', args: { p_neg_id: get('talk'), p_kind: kind, p_amount: amount, p_note: note }, done: 'Saved.', bulk: false };
    }
    case 'fee_off': {
      const value = money(get('amount'));
      if (!value) return { error: 'Write the discount.' };
      const kind = get('unit') === 'percent' ? 'percent' : 'amount';
      if (kind === 'percent' && value > 100) return { error: 'A discount cannot be more than 100%.' };
      return { fn: 'request_discount', args: { p_neg_id: get('talk'), p: { kind, value, fee_id: get('fee') || null, reason: get('reason') || null, note } }, done: 'Discount given.', bulk: false };
    }
    case 'fee_concession':
      return { fn: 'request_concession', args: { p_neg_id: get('talk'), p_type_id: get('value'), p_note: note }, done: 'Discount given.', bulk: false };
    case 'fee_take_back':
      return { fn: 'cancel_discount', args: { p_id: get('discount') }, done: 'Discount taken back.', bulk: false };
    case 'fee_answer':
      return { fn: 'decide_discount', args: { p_id: get('discount'), p_approve: get('value') === '1', p_note: note }, done: get('value') === '1' ? 'Approved.' : 'Answered: not now.', bulk: false };
    case 'fee_new_list':
      return { fn: 'fee_apply_course_list', args: { p_lead_id: id }, done: 'The new fee list is used.', bulk: false };
    default:
      return null;
  }
}

/** A discount over the person's limit waits for somebody else; the message says so. */
export const waits = (data: unknown): boolean => (data as { status?: string } | null)?.status === 'pending';
