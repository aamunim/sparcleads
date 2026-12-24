import Link from 'next/link';
import type { ReactNode } from 'react';
import { Pill } from '@/components/console/ui';
import type { Lang, T } from '@/lib/consoleText';
import { serverSupabase } from '@/lib/supabase/server';
import { taka } from '@/lib/consoleUi';
import { hoursMinutes } from '@/lib/web';
import { OUTCOME, RATING, waLink, when } from '@/lib/webLeads';
import { canTalk } from '@/lib/webFee';
import { withFormulas } from '@/lib/formula';
import { ownShown, type FieldDef } from '@/lib/webForm';
import { choicesFor, itemName, type Lookups } from '@/lib/webLookups';
import { canPay, type PayInfo } from '@/lib/webPay';
import type { LeadFiles, Voice } from '@/lib/webMedia';
import { ActForm } from './ActForm';
import { FileList } from './FileList';
import { LeadActs } from './LeadActs';
import { PaperList, type Papers } from './PaperList';
import { VoiceList } from './VoiceList';

type Lead = {
  custom?: Record<string, unknown> | null;
  id: string; name: string | null; phone: string | null; alt_phone: string | null; extra_phones: string[] | null; whatsapp_number: string | null;
  email: string | null; area: string | null; guardian_name: string | null; guardian_phone: string | null; guardian_relation: string | null;
  source_id: string | null; rating: string | null; score: number | null; notes: string | null; stage_id: string; assigned_to: string | null;
  created_at: string; next_follow_up_at: string | null; closed_at: string | null; version: number;
};
type Got = { redirect?: string; lead: Lead; courses: string[]; tags: string[]; can_edit: boolean; can_assign: boolean };
type Touch = { kind: 'call' | 'note'; at: string; by: string | null; outcome: string | null; direction: string | null; channel: string | null; duration_sec: number | null; text: string | null };
type Pipeline = {
  history: { from: string | null; to: string; at: string; note: string | null; by: string | null }[];
  follow_up: { due_at: string; note: string | null } | null;
  lost: { at: string; note: string | null; reason: string | null; by: string | null } | null;
  admission: { admitted_at: string | null; cancelled_at: string | null; cancel_reason?: string | null; course: string | null; batch: string | null; section: string | null; student_ref: string | null } | null;
};
type Fee = Omit<PayInfo, 'negotiations'> & {
  can_use: boolean; can_edit: boolean; can_void: boolean; paid: number; due: number | null;
  negotiations: { id: string; course_id: string; paid: number; course: string; course_bn: string | null; status: string; numbers: { full: number; discount: number; final: number } }[];
  payments: { id: string; kind: string; receipt_no: string | null; amount: number; method: string; paid_at: string; received_by: string | null; voided_at: string | null }[];
};
type Own = { title: 'lead' | 'student'; defs: FieldDef[]; values: Record<string, unknown> };
export type LeadData = { voice: Voice[]; files: LeadFiles | null; papers: Papers | null; places: string[]; fee: Fee | null; got: Got; touches: Touch[]; pipeline: Pipeline | null; starred: boolean; canAdmit: boolean; canCancel: boolean; own: Own[] };

/** One lead with its newest calls, notes and stages. A merged lead gives the one it went into. */
export async function readLead(id: string): Promise<LeadData | { error: string }> {
  const supabase = (await serverSupabase())!;
  const { data, error } = await supabase.rpc('lead_get', { p_id: id });
  if (error) return { error: error.message };
  const got = data as unknown as Got;
  if (got.redirect) return got.redirect === id ? { error: 'This lead no longer exists.' } : readLead(got.redirect);
  const [touches, pipeline, star, papers, fee, places, admit, cancel, voice, files] = await Promise.all([
    supabase.rpc('lead_touches', { p_lead_id: id, p_limit: 10 }), supabase.rpc('lead_pipeline', { p_lead_id: id }),
    supabase.from('lead_stars').select('lead_id').eq('lead_id', id).limit(1), // row security: only my own stars
    supabase.rpc('lead_papers', { p_lead_id: id }), supabase.rpc('lead_fee', { p_lead_id: id }), supabase.rpc('paper_place_suggestions'),
    supabase.rpc('can_mark_admitted'), supabase.rpc('can_cancel_admission'),
    supabase.rpc('lead_voice_notes', { p_lead: id }), supabase.rpc('lead_files_list', { p_lead: id }),
    supabase.rpc('touch_lead', { p_lead_id: id }), // counts as opened, as in the app
  ]);
  // the institution's own fields (D229), and the student's own once admitted (D258)
  const student = !!(pipeline.data as unknown as Pipeline | null)?.admission?.admitted_at;
  const [leadDefs, studentDefs, studentGot] = await Promise.all([
    supabase.rpc('fields_list', { p_entity: 'lead' }), student ? supabase.rpc('fields_list', { p_entity: 'student' }) : null, student ? supabase.rpc('student_fields', { p_lead_id: id }) : null,
  ]);
  const own: Own[] = [
    { title: 'lead', defs: (leadDefs.data ?? []) as unknown as FieldDef[], values: got.lead.custom ?? {} },
    { title: 'student', defs: (studentDefs?.data ?? []) as unknown as FieldDef[], values: (studentGot?.data as unknown as { values: Record<string, unknown> | null } | null)?.values ?? {} },
  ];
  return {
    voice: (voice.data as unknown as { notes?: Voice[] } | null)?.notes ?? [], files: files.data as unknown as LeadFiles | null,
    own, got, touches: (touches.data ?? []) as unknown as Touch[], pipeline: pipeline.data as unknown as Pipeline | null,
    starred: !!star.data?.length, canAdmit: admit.data === true, canCancel: cancel.data === true,
    papers: papers.data as unknown as Papers | null, places: (places.data ?? []) as unknown as string[], fee: fee.data as unknown as Fee | null,
  };
}

function Row({ label, children }: { label: string; children: ReactNode }) {
  return children ? <><dt>{label}</dt><dd>{children}</dd></> : null;
}

/** The filled own fields as rows, in the order the institution set. */
function OwnRows({ own, t, lang }: { own: Own; t: T; lang: Lang }) {
  return own.defs.map((f) => {
    const x = ownShown(f, own.values[f.key], lang, t);
    return x && (
      <Row key={f.key} label={(lang === 'bn' && f.label_bn) || f.label_en}>
        {x.href ? <a href={x.href} {...(f.type === 'url' && { target: '_blank', rel: 'noreferrer' })}>{x.text}</a> : <span style={{ whiteSpace: 'pre-wrap' }}>{x.text}</span>}
      </Row>
    );
  });
}

/** The fee and its receipts, for people who use fees; taking and voiding by who may (D346). */
function FeeList({ data, lead, back, t, lang, at }: { data: Fee | null; lead: string; back: string; t: T; lang: Lang; at: (iso: string) => string }) {
  if (!data?.enabled) return null;
  const pay = canPay(data);
  const talk = data.can_use && (data.negotiations.length > 0 || canTalk(data));
  if (!pay && !talk && (!data.can_use || !data.payments.length)) return null;
  return (
    <details>
      <summary>{Number(data.due) > 0 ? t('Fee: {0} paid, {1} due', taka(data.paid), taka(data.due)) : t('Fee: {0} paid', taka(data.paid))}</summary>
      <dl className="kv">
        {data.negotiations.map((n) => (
          <Row key={n.id} label={(lang === 'bn' && n.course_bn) || n.course}>
            <b>{taka(n.numbers.final)}</b>{n.numbers.discount > 0 && <span className="muted"> {t('({0} less {1})', taka(n.numbers.full), taka(n.numbers.discount))}</span>}{' '}
            {n.status === 'locked' ? <Pill tone="ok">{t('Final')}</Pill> : <Pill>{t('Talking')}</Pill>}
          </Row>
        ))}
      </dl>
      <ul className="list pays">
        {data.payments.map((x) => (
          <li key={x.id}>
            <span className="grow"><Link href={`/app/receipt/${x.id}?lead=${lead}`}>{x.receipt_no}</Link><span className="muted" style={{ display: 'block' }}>{[at(x.paid_at), x.method, x.received_by].filter(Boolean).join(' · ')}</span></span>
            {x.voided_at ? <Pill>{t('Void')}</Pill> : <b>{x.kind === 'refund' ? '−' : ''}{taka(x.amount)}</b>}
            {data.can_void && !x.voided_at && (
              <details className="act">
                <summary className="btn secondary small">{t('Make void')}</summary>
                <ActForm back={back}>
                  <input type="hidden" name="id" value={lead} /><input type="hidden" name="do" value="pay_void" /><input type="hidden" name="payment" value={x.id} />
                  <label>{t('Why? The receipt stays, marked void.')}<input name="note" required maxLength={300} /></label>
                  <button type="submit" className="danger">{t('Make void')}</button>
                </ActForm>
              </details>
            )}
          </li>
        ))}
      </ul>
      <div className="acts">
        {pay && <Link className="btn small" href={`/app/leads/${lead}/pay`}>{t('Take a payment')}</Link>}
        {talk && <Link className="btn secondary small" href={`/app/leads/${lead}/fee`}>{t('Fee talk and discounts')}</Link>}
      </div>
    </details>
  );
}

/** What the side panel and the lead's own page show. */
export function LeadBody({ data, look, t, lang, back }: { data: LeadData; look: Lookups; t: T; lang: Lang; back: string }) {
  const { lead, courses, tags } = data.got;
  const p = data.pipeline;
  const own = data.own.map((o) => ({ ...o, values: withFormulas(o.defs, o.values, lead, look.timeZone) }));
  const at = (iso: string | null) => when(iso, lang, look.timeZone);
  const name = (list: { id: string; name: string; name_bn?: string | null; is_active: boolean }[], id: string | null) => itemName(list.find((x) => x.id === id), lang);
  const numbers = [...new Set([lead.phone, lead.alt_phone, ...(lead.extra_phones ?? [])].filter((x): x is string => !!x))];
  const wa = waLink(lead.whatsapp_number || lead.phone);
  const late = lead.next_follow_up_at && new Date(lead.next_follow_up_at) < new Date();
  const kind = look.stages.find((x) => x.id === lead.stage_id)?.kind;
  const { stages, reasons, people } = choicesFor(look, courses, lang);
  const talk = (sec: number) => { const [h, m] = hoursMinutes(sec); return h ? t('{0} h {1} min', h, m) : t('{0} min', m); };
  return (
    <>
      <div className="row">
        <Pill tone={lead.closed_at ? 'neutral' : 'info'}>{name(look.stages, lead.stage_id)}</Pill>
        {lead.rating && RATING[lead.rating] && <Pill tone={RATING[lead.rating].tone}>{t(RATING[lead.rating].label)}</Pill>}
        {tags.map((id) => <Pill key={id}>{name(look.tags, id)}</Pill>)}
      </div>
      {data.got.can_edit ? (
        <LeadActs
          key={lead.id} id={lead.id} back={back} starred={data.starred} rating={lead.rating} canGive={data.got.can_assign}
          closed={kind === 'open' ? 'open' : kind === 'lost' ? 'lost' : 'done'} reasons={reasons}
          stages={stages.filter((x) => x.id !== lead.stage_id)} people={people.filter((x) => x.id !== lead.assigned_to)}
        />
      ) : <p className="muted">{t('You can look at this lead, not change it.')}</p>}
      {data.got.can_edit && data.canAdmit && (kind === 'open' || kind === 'lost') && (
        <p style={{ margin: 0 }}><Link className="btn small" href={`/app/leads/${lead.id}/admit`}>{t('Admit')}</Link></p>
      )}
      {p?.admission?.admitted_at && !p.admission.cancelled_at && (
        <p>{t('Admitted')}: {[p.admission.course, p.admission.batch, p.admission.section, p.admission.student_ref].filter(Boolean).join(' · ')}</p>
      )}
      {p?.admission?.cancelled_at && <p>{t('Admission cancelled')}{p.admission.cancel_reason && `: ${p.admission.cancel_reason}`}</p>}
      {data.got.can_edit && data.canCancel && p?.admission?.admitted_at && !p.admission.cancelled_at && (
        <details className="act">
          <summary className="btn secondary small">{t('Cancel the admission')}</summary>
          <ActForm back={back}>
            <input type="hidden" name="id" value={lead.id} /><input type="hidden" name="do" value="cancel_admission" />
            <label>{t('Why is it cancelled?')}<input name="note" required maxLength={200} /></label>
            <button type="submit" className="danger">{t('Cancel the admission')}</button>
          </ActForm>
        </details>
      )}
      {p?.lost && <p>{t('Not now')}: {[p.lost.reason, p.lost.note].filter(Boolean).join(' · ')}</p>}
      <dl className="kv">
        <Row label={t('Phone')}>{numbers.map((n) => <span key={n} style={{ marginRight: 10 }}><a href={`tel:${n}`}>{n}</a></span>)}</Row>
        <Row label={t('WhatsApp')}>{wa && <a href={wa} target="_blank" rel="noreferrer">{t('Open chat')}</a>}</Row>
        <Row label={t('Email')}>{lead.email && <a href={`mailto:${lead.email}`}>{lead.email}</a>}</Row>
        <Row label={t('Course')}>{courses.map((id) => name(look.courses, id)).filter(Boolean).join(', ')}</Row>
        <Row label={t('With')}>{look.people.find((x) => x.user_id === lead.assigned_to)?.name ?? (lead.assigned_to ? '' : t('Nobody'))}</Row>
        <Row label={t('Next call')}>
          {lead.next_follow_up_at && <><Pill tone={late ? 'danger' : 'info'}>{at(lead.next_follow_up_at)}</Pill>{p?.follow_up?.note && ` ${p.follow_up.note}`}</>}
        </Row>
        <Row label={t('Guardian')}>
          {(lead.guardian_name || lead.guardian_phone) && (
            <>{[lead.guardian_name, lead.guardian_relation].filter(Boolean).join(', ')} {lead.guardian_phone && <a href={`tel:${lead.guardian_phone}`}>{lead.guardian_phone}</a>}</>
          )}
        </Row>
        <Row label={t('Area')}>{lead.area}</Row>
        <Row label={t('Source')}>{name(look.sources, lead.source_id)}</Row>
        {own.filter((o) => o.title === 'lead').map((o) => <OwnRows key={o.title} own={o} t={t} lang={lang} />)}
        <Row label={t('Score')}>{lead.score}</Row>
        <Row label={t('Added')}>{at(lead.created_at)}</Row>
      </dl>
      {own.filter((o) => o.title === 'student' && o.defs.some((f) => ownShown(f, o.values[f.key], lang, t))).map((o) => (
        <details key={o.title}><summary>{t('Student details')}</summary><dl className="kv"><OwnRows own={o} t={t} lang={lang} /></dl></details>
      ))}
      <PaperList key={`papers-${lead.id}`} lead={lead.id} data={data.papers} places={data.places} back={back} />
      <FileList key={`files-${lead.id}`} data={data.files} timeZone={look.timeZone} t={t} lang={lang} />
      <VoiceList key={`voice-${lead.id}`} notes={data.voice} timeZone={look.timeZone} />
      <FeeList key={`fee-${lead.id}`} data={data.fee} lead={lead.id} back={back} t={t} lang={lang} at={at} />
      <h3>{t('Last calls and notes')}</h3>
      {data.touches.length === 0 && <p className="muted">{t('No call or note yet.')}</p>}
      <ul className="timeline">
        {data.touches.map((x, i) => (
          <li key={i}>
            <b>{x.kind === 'note' ? t('Note') : t(OUTCOME[x.outcome ?? ''] ?? 'Call')}</b>
            {x.kind === 'call' && !!x.duration_sec && ` · ${talk(x.duration_sec)}`}
            <span className="muted" style={{ display: 'block' }}>{[at(x.at), x.by].filter(Boolean).join(' · ')}</span>
            {x.text && <span style={{ whiteSpace: 'pre-wrap' }}>{x.text}</span>}
          </li>
        ))}
      </ul>
      {!!p?.history.length && (
        <details>
          <summary>{t('Stages so far ({0})', p.history.length)}</summary>
          <ul className="timeline">
            {p.history.map((h, i) => (
              <li key={i}>
                <b>{name(look.stages, h.to)}</b>
                <span className="muted" style={{ display: 'block' }}>{[at(h.at), h.by].filter(Boolean).join(' · ')}</span>
                {h.note}
              </li>
            ))}
          </ul>
        </details>
      )}
      {lead.notes && (
        <details><summary>{t('All notes')}</summary><p style={{ whiteSpace: 'pre-wrap' }}>{lead.notes}</p></details>
      )}
    </>
  );
}
