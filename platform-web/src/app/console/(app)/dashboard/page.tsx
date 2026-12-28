import Link from 'next/link';
import { statusLabel } from '@/lib/console';
import { attentionItems, greeting, statusTone, taka, trend } from '@/lib/consoleUi';
import { serverSupabase } from '@/lib/supabase/server';
import { Icon } from '@/components/console/Icon';
import { Card, Empty, ErrorNote, IconTile, Kpi, PageHeader, Pill } from '@/components/console/ui';
import { getT } from '@/lib/consoleLang';

type Whose = { id: string; name: string; n: number };
type Dash = {
  days: number;
  institutions: { total: number; by_status: Record<string, number>; new: number; trials_ending: number };
  revenue: { mrr: number; paying: number };
  usage: { dau: number; wau: number; mau: number; leads: number; admissions: number; sms: number; ai_runs: number; ai_cost_usd: number };
  health: { cron_failures: { job: string; failures: number }[]; open_crashes: number; open_topics: number; dead_webhooks_24h: number; sms_failed: number;
    tick_errors?: { job: string; id: string | null; name: string | null; n: number }[];
    dead_webhooks_of?: Whose[]; sms_failed_of?: Whose[]; credits_low?: { id: string; name: string; kind: string; left: number }[] };
  daily: { day: string; institutions: number; leads: number }[];
};

type Revenue = {
  collected: number;
  refunded: number;
  written_off: number;
  open: { count: number; total: number; overdue: number; overdue_total: number };
  past_due: number;
  mrr_then: number | null;
  daily: { day: string; mrr: number; collected: number; refunded: number; paying: number; new: number; staff_active: number }[];
};

type OpenInvoice = { payments: { method: string; status: string }[] };
type DeleteReq = { institution: string | null; state: string; mine: boolean; expires_at: string };

const RANGES = [7, 30, 90];
const GATEWAY_METHODS = ['bkash', 'nagad', 'card'];
const num = (n: number) => (Number(n) || 0).toLocaleString('en-IN');

// Dashboard (§8.4.2, D222): what needs a person today first, then the numbers. Counts only, live, Dhaka days.
export default async function Dashboard({ searchParams }: { searchParams: Promise<{ days?: string }> }) {
  const t = await getT();
  const { days } = await searchParams;
  const n = RANGES.includes(Number(days)) ? Number(days) : 30;
  const supabase = await serverSupabase();
  const { data, error } = await supabase!.rpc('platform_dashboard', { p_days: n });
  if (error) return <ErrorNote message={error.message} retry={`/console/dashboard?days=${n}`} />;
  const d = data as unknown as Dash;
  // Money needs billing or institutions.read; without it those parts are left out.
  const [{ data: rv }, { data: unread }, { data: dels }, { data: open }, { data: me }] = await Promise.all([
    supabase!.rpc('platform_revenue', { p_days: n }),
    supabase!.rpc('platform_support_unread'),
    supabase!.rpc('platform_delete_requests'),
    supabase!.rpc('platform_invoices', { p_status: 'open' }),
    supabase!.auth.getUser(),
  ]);
  const rev = rv as unknown as Revenue | null;
  const deletes = ((dels ?? []) as unknown as DeleteReq[]).filter((x) => x.state === 'pending');
  const gatewayChecks = ((open ?? []) as unknown as OpenInvoice[])
    .filter((i) => i.payments.some((p) => p.status === 'pending' && GATEWAY_METHODS.includes(p.method))).length;
  const items = attentionItems({
    overdue: rev ? { count: rev.open.overdue, total: rev.open.overdue_total } : null,
    pastDue: rev?.past_due,
    trialsEnding: d.institutions.trials_ending,
    supportUnread: Number(unread) || 0,
    openTopics: d.health.open_topics,
    deletes,
    gatewayChecks,
    cronFailures: d.health.cron_failures,
    tickErrors: d.health.tick_errors,
    deadWebhooks: d.health.dead_webhooks_24h,
    openCrashes: d.health.open_crashes,
    smsFailed: d.health.sms_failed,
    deadWebhooksOf: d.health.dead_webhooks_of,
    smsFailedOf: d.health.sms_failed_of,
    creditsLow: d.health.credits_low,
  }, new Date(), t);
  const daily = rev?.daily ?? [];
  const mrrTrend = trend(d.revenue.mrr, rev?.mrr_then);
  const name = (me.user?.email ?? '').split('@')[0];
  const maxPaid = Math.max(1, ...daily.map((x) => Number(x.collected)));
  const maxLeads = Math.max(1, ...d.daily.map((x) => x.leads));
  const byStatus = Object.entries(d.institutions.by_status).sort((a, b) => b[1] - a[1]);
  const total = Math.max(1, d.institutions.total);

  return (
    <main>
      <PageHeader
        title={`${t(greeting())}${name ? `, ${name}` : ''}`}
        subtitle={items.length ? t('{0} thing{1} need you today', items.length, items.length === 1 ? '' : 's') : t('Nothing needs you right now')}
        actions={
          <nav className="tabs" aria-label={t('Period')} style={{ border: 0 }}>
            {RANGES.map((r) => (
              <a key={r} href={`/console/dashboard?days=${r}`} aria-current={r === n ? 'page' : undefined}>{r} {t('days')}</a>
            ))}
          </nav>
        }
      />

      <div className="kpis">
        <Kpi label={t('MRR')} value={taka(d.revenue.mrr)} sub={mrrTrend ? t('{0} in {1} days', mrrTrend.text, n) : undefined} subTone={mrrTrend?.dir}
          spark={daily.map((x) => Number(x.mrr))} sparkTone="ok" />
        <Kpi label={t('Paying institutions')} value={num(d.revenue.paying)} sub={t('{0} in all', num(d.institutions.total))}
          spark={daily.map((x) => Number(x.paying))} href="/console?status=active" />
        <Kpi label={t('Collected in {0} days', n)} value={rev ? taka(rev.collected) : '—'}
          sub={rev && Number(rev.refunded) > 0 ? t('{0} refunded', taka(rev.refunded)) : undefined}
          spark={daily.map((x) => Number(x.collected))} href="/console/billing?status=paid" />
        <Kpi label={t('Overdue')} value={rev ? taka(rev.open.overdue_total) : '—'}
          sub={rev ? t('{0} of {1} open invoices', rev.open.overdue, rev.open.count) : undefined} subTone={rev && rev.open.overdue ? 'down' : 'flat'}
          href="/console/billing?status=open" />
        <Kpi label={t('New leads in {0} days', n)} value={num(d.usage.leads)} sub={t('{0} admissions', num(d.usage.admissions))}
          spark={d.daily.map((x) => x.leads)} />
        <Kpi label={t('Trials ending in 7 days')} value={num(d.institutions.trials_ending)} sub={t('{0} new in {1} days', num(d.institutions.new), n)}
          href="/console?trial=1" />
      </div>

      <div className="split">
        <div className="main-col">
          <Card title={<h2 style={{ display: 'flex', alignItems: 'center', gap: 8 }}>{t('Needs attention')} {items.length > 0 && <span className="badge">{items.length}</span>}</h2>}>
            {items.length === 0 ? (
              <Empty title={t('All clear')} hint={t('No overdue invoices, waiting requests, unread messages or failing jobs.')} />
            ) : (
              <ul className="list">
                {items.map((a) => (
                  <li key={a.key}>
                    <IconTile icon={a.icon} tone={a.tone} />
                    <div className="grow">
                      <div style={{ fontWeight: 600 }}>{a.title}</div>
                      <div className="muted">{a.detail}</div>
                      {!!a.links?.length && (
                        <div style={{ display: 'flex', flexWrap: 'wrap', gap: '2px 12px', marginTop: 4 }}>
                          {a.links.map((l) => <a key={l.label} href={l.href}>{l.label}</a>)}
                        </div>
                      )}
                    </div>
                    <a className="btn secondary small" href={a.href}>{a.action} <Icon name="arrow" size={14} /></a>
                  </li>
                ))}
              </ul>
            )}
          </Card>

          <Card title={t('Leads per day')} actions={<span className="muted">{num(d.usage.leads)} {t('in')} {n} {t('days')}</span>}>
            <div className="bars" role="img" aria-label={t('Leads created per day')}>
              {d.daily.map((x) => (
                <div key={x.day} title={t('{0}: {1} leads, {2} new institutions', x.day, x.leads, x.institutions)}
                  style={{ height: `${Math.round((x.leads / maxLeads) * 100)}%` }} />
              ))}
            </div>
          </Card>

          {daily.length > 0 && (
            <Card title={t('Money collected per day')} actions={<span className="muted">{t('from the nightly stats (02:35 Dhaka)')}</span>}>
              <div className="bars" role="img" aria-label={t('Money collected per day')}>
                {daily.map((x) => (
                  <div key={x.day} title={t('{0}: {1} collected, MRR {2}, {3} paying', x.day, taka(x.collected), taka(x.mrr), x.paying)}
                    style={{ height: `${Math.round((Number(x.collected) / maxPaid) * 100)}%` }} />
                ))}
              </div>
            </Card>
          )}
        </div>

        <div className="side-col">
          <Card title={t('Institutions by status')} actions={<a href="/console">{t('All')}</a>}>
            <ul className="list">
              {byStatus.map(([s, c]) => (
                <li key={s}>
                  <a href={`/console?status=${s}`} style={{ width: 120 }}><Pill tone={statusTone(s)}>{t(statusLabel(s))}</Pill></a>
                  <div className="grow"><div className="meter"><span style={{ width: `${Math.round((c / total) * 100)}%` }} /></div></div>
                  <strong style={{ width: 40, textAlign: 'right' }}>{num(c)}</strong>
                </li>
              ))}
            </ul>
          </Card>

          <Card title={t('Usage')}>
            <dl className="kv">
              <dt>{t('Staff today')}</dt><dd>{num(d.usage.dau)}</dd>
              <dt>{t('This week')}</dt><dd>{num(d.usage.wau)}</dd>
              <dt>{t('This month')}</dt><dd>{num(d.usage.mau)}</dd>
              <dt>{t('SMS sent')}</dt><dd>{num(d.usage.sms)}</dd>
              <dt>{t('AI runs')}</dt><dd>{num(d.usage.ai_runs)} · ${d.usage.ai_cost_usd}</dd>
            </dl>
          </Card>

          {rev && (
            <Card title={t('Money')}>
              <dl className="kv">
                <dt>{t('Open invoices')}</dt><dd><a href="/console/billing?status=open">{rev.open.count} · {taka(rev.open.total)}</a></dd>
                <dt>{t('Past due')}</dt><dd><a href="/console?status=past_due">{rev.past_due} {t('institutions')}</a></dd>
                <dt>{t('Refunded')}</dt><dd>{taka(rev.refunded)}</dd>
                <dt>{t('Written off')}</dt><dd>{taka(rev.written_off)}</dd>
                {rev.mrr_then != null && <><dt>{t('MRR')} {n} {t('days ago')}</dt><dd>{taka(rev.mrr_then)}</dd></>}
              </dl>
            </Card>
          )}

          <Card title={t('System health')}>
            <dl className="kv">
              <dt>{t('Open crashes')}</dt><dd><Link href="/console/crashes">{d.health.open_crashes}</Link></dd>
              <dt>{t('Open topics')}</dt><dd><Link href="/console/support">{d.health.open_topics}</Link></dd>
              <dt>{t('Dead webhooks (24 h)')}</dt><dd>{d.health.dead_webhooks_24h}</dd>
              <dt>{t('SMS failed')}</dt><dd>{d.health.sms_failed}</dd>
              <dt>{t('Cron failures (24 h)')}</dt><dd className={d.health.cron_failures.length ? 'error' : undefined}>
                {d.health.cron_failures.reduce((a, c) => a + c.failures, 0)}</dd>
            </dl>
          </Card>
        </div>
      </div>
    </main>
  );
}
