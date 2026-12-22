import type { ReactNode } from 'react';
import { Pill } from '@/components/console/ui';
import type { Lang, T } from '@/lib/consoleText';
import { serverSupabase } from '@/lib/supabase/server';
import { hoursMinutes } from '@/lib/web';
import { OUTCOME, RATING, waLink, when } from '@/lib/webLeads';
import { choicesFor, itemName, type Lookups } from '@/lib/webLookups';
import { LeadActs } from './LeadActs';

type Lead = {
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
  admission: { admitted_at: string | null; cancelled_at: string | null; course: string | null; batch: string | null; section: string | null; student_ref: string | null } | null;
};
export type LeadData = { got: Got; touches: Touch[]; pipeline: Pipeline | null; starred: boolean };

/** One lead with its newest calls, notes and stages. A merged lead gives the one it went into. */
export async function readLead(id: string): Promise<LeadData | { error: string }> {
  const supabase = (await serverSupabase())!;
  const { data, error } = await supabase.rpc('lead_get', { p_id: id });
  if (error) return { error: error.message };
  const got = data as unknown as Got;
  if (got.redirect) return got.redirect === id ? { error: 'This lead no longer exists.' } : readLead(got.redirect);
  const [touches, pipeline, star] = await Promise.all([
    supabase.rpc('lead_touches', { p_lead_id: id, p_limit: 10 }), supabase.rpc('lead_pipeline', { p_lead_id: id }),
    supabase.from('lead_stars').select('lead_id').eq('lead_id', id).limit(1), // row security: only my own stars
    supabase.rpc('touch_lead', { p_lead_id: id }), // counts as opened, as in the app
  ]);
  return { got, touches: (touches.data ?? []) as unknown as Touch[], pipeline: pipeline.data as unknown as Pipeline | null, starred: !!star.data?.length };
}

function Row({ label, children }: { label: string; children: ReactNode }) {
  return children ? <><dt>{label}</dt><dd>{children}</dd></> : null;
}

/** What the side panel and the lead's own page show. */
export function LeadBody({ data, look, t, lang, back }: { data: LeadData; look: Lookups; t: T; lang: Lang; back: string }) {
  const { lead, courses, tags } = data.got;
  const p = data.pipeline;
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
      {p?.admission?.admitted_at && !p.admission.cancelled_at && (
        <p>{t('Admitted')}: {[p.admission.course, p.admission.batch, p.admission.section, p.admission.student_ref].filter(Boolean).join(' · ')}</p>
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
        <Row label={t('Score')}>{lead.score}</Row>
        <Row label={t('Added')}>{at(lead.created_at)}</Row>
      </dl>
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
