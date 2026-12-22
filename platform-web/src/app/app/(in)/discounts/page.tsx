import Link from 'next/link';
import { Card, Empty, ErrorNote, PageHeader } from '@/components/console/ui';
import { ActForm } from '@/components/web/ActForm';
import { taka } from '@/lib/consoleUi';
import { serverSupabase } from '@/lib/supabase/server';
import { when } from '@/lib/webLeads';
import { timeZone } from '@/lib/webLookups';
import { getWebLang, getWebT, webState } from '@/lib/webSession';

type Row = {
  id: string; lead_id: string; lead: string | null; fee_name: string | null; amount: number; percent_after: number; course: string; course_bn: string | null; full: number;
  reason: string | null; note: string | null; by: string | null; at: string; can_approve: boolean; can_reject: boolean;
};

// Discounts that wait for an answer (D349), as the app's own screen.
export default async function Discounts() {
  const state = await webState();
  const supabase = await serverSupabase();
  if (state.kind !== 'in' || !supabase) return null; // the layout says why
  const [t, lang, tz] = await Promise.all([getWebT(), getWebLang(), timeZone(state.member.institution_id)]);
  const { data, error } = await supabase.rpc('discount_queue');
  if (error) return <ErrorNote message={error.message} />;
  const { limit, rows } = data as unknown as { limit: number; rows: Row[] };
  const may = Number(limit) >= 100 ? t('You can approve any discount.') : Number(limit) > 0 ? t('You can approve up to {0}% of the course fee.', Number(limit)) : t('You can ask for discounts; a team lead or admin answers.');
  return (
    <main>
      <PageHeader title={t('Discount requests')} subtitle={may} />
      <Card>
        {!rows.length ? <Empty title={t('No discount request is waiting')} /> : (
          <ul className="list">
            {rows.map((x) => (
              <li key={x.id} style={{ flexWrap: 'wrap' }}>
                <span className="grow">
                  <Link href={`/app/leads/${x.lead_id}/fee`}>{x.lead || t('No name')}</Link>{' '}
                  <b>{t('{0} off {1}', taka(x.amount), x.fee_name || t('Full fee'))}</b>
                  <span className="muted" style={{ display: 'block' }}>
                    {[(lang === 'bn' && x.course_bn) || x.course, t('in all {0}% of {1}', Number(x.percent_after), taka(x.full)), x.reason, x.note, x.by, when(x.at, lang, tz)].filter(Boolean).join(' · ')}
                  </span>
                </span>
                {(x.can_approve || x.can_reject) && (
                  <details className="act">
                    <summary className="btn secondary small">{t('Answer')}</summary>
                    <ActForm back="/app/discounts">
                      <input type="hidden" name="id" value={x.lead_id} /><input type="hidden" name="do" value="fee_answer" /><input type="hidden" name="discount" value={x.id} />
                      {!x.can_approve && <p className="muted" style={{ margin: 0 }}>{t('This is over your limit; you can only answer "not now".')}</p>}
                      <label>{t('Note to them (optional)')}<input name="note" maxLength={500} /></label>
                      <span className="row">
                        {x.can_approve && <button type="submit" name="value" value="1">{t('Approve')}</button>}
                        {x.can_reject && <button type="submit" name="value" value="0" className="secondary">{t('Not now')}</button>}
                      </span>
                    </ActForm>
                  </details>
                )}
              </li>
            ))}
          </ul>
        )}
      </Card>
      <p className="muted">{t('Requests that follow an approval flow are answered in the app, in Approvals.')}</p>
    </main>
  );
}
