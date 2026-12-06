import Link from 'next/link';
import { statusLabel } from '@/lib/console';
import { attentionItems, greeting, statusTone, taka, trend } from '@/lib/consoleUi';
import { serverSupabase } from '@/lib/supabase/server';
import { Icon } from '@/components/console/Icon';
import { Card, Empty, ErrorNote, IconTile, Kpi, PageHeader, Pill } from '@/components/console/ui';

type Dash = {
  days: number;
  institutions: { total: number; by_status: Record<string, number>; new: number; trials_ending: number };
  revenue: { mrr: number; paying: number };
  usage: { dau: number; wau: number; mau: number; leads: number; admissions: number; sms: number; ai_runs: number; ai_cost_usd: number };
  health: { cron_failures: { job: string; failures: number }[]; open_crashes: number; open_topics: number; dead_webhooks_24h: number; sms_failed: number };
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
    deadWebhooks: d.health.dead_webhooks_24h,
    openCrashes: d.health.open_crashes,
    smsFailed: d.health.sms_failed,
  });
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
        title={`${greeting()}${name ? `, ${name}` : ''}`}
        subtitle={items.length ? `${items.length} thing${items.length === 1 ? '' : 's'} need you today` : 'Nothing needs you right now'}
        actions={
          <nav className="tabs" aria-label="Period" style={{ border: 0 }}>
            {RANGES.map((r) => (
              <a key={r} href={`/console/dashboard?days=${r}`} aria-current={r === n ? 'page' : undefined}>{r} days</a>
            ))}
          </nav>
        }
      />

      <div className="kpis">
        <Kpi label="MRR" value={taka(d.revenue.mrr)} sub={mrrTrend ? `${mrrTrend.text} in ${n} days` : undefined} subTone={mrrTrend?.dir}
          spark={daily.map((x) => Number(x.mrr))} sparkTone="ok" />
        <Kpi label="Paying institutions" value={num(d.revenue.paying)} sub={`${num(d.institutions.total)} in all`}
          spark={daily.map((x) => Number(x.paying))} href="/console?status=active" />
        <Kpi label={`Collected in ${n} days`} value={rev ? taka(rev.collected) : '—'}
          sub={rev && Number(rev.refunded) > 0 ? `${taka(rev.refunded)} refunded` : undefined}
          spark={daily.map((x) => Number(x.collected))} href="/console/billing?status=paid" />
        <Kpi label="Overdue" value={rev ? taka(rev.open.overdue_total) : '—'}
          sub={rev ? `${rev.open.overdue} of ${rev.open.count} open invoices` : undefined} subTone={rev && rev.open.overdue ? 'down' : 'flat'}
          href="/console/billing?status=open" />
        <Kpi label={`New leads in ${n} days`} value={num(d.usage.leads)} sub={`${num(d.usage.admissions)} admissions`}
          spark={d.daily.map((x) => x.leads)} />
        <Kpi label="Trials ending in 7 days" value={num(d.institutions.trials_ending)} sub={`${num(d.institutions.new)} new in ${n} days`}
          href="/console?trial=1" />
      </div>

      <div className="split">
        <div className="main-col">
          <Card title={<h2 style={{ display: 'flex', alignItems: 'center', gap: 8 }}>Needs attention {items.length > 0 && <span className="badge">{items.length}</span>}</h2>}>
            {items.length === 0 ? (
              <Empty title="All clear" hint="No overdue invoices, waiting requests, unread messages or failing jobs." />
            ) : (
              <ul className="list">
                {items.map((a) => (
                  <li key={a.key}>
                    <IconTile icon={a.icon} tone={a.tone} />
                    <div className="grow">
                      <div style={{ fontWeight: 600 }}>{a.title}</div>
                      <div className="muted">{a.detail}</div>
                    </div>
                    <a className="btn secondary small" href={a.href}>{a.action} <Icon name="arrow" size={14} /></a>
                  </li>
                ))}
              </ul>
            )}
          </Card>

          <Card title="Leads per day" actions={<span className="muted">{num(d.usage.leads)} in {n} days</span>}>
            <div className="bars" role="img" aria-label="Leads created per day">
              {d.daily.map((x) => (
                <div key={x.day} title={`${x.day}: ${x.leads} leads, ${x.institutions} new institutions`}
                  style={{ height: `${Math.round((x.leads / maxLeads) * 100)}%` }} />
              ))}
            </div>
          </Card>

          {daily.length > 0 && (
            <Card title="Money collected per day" actions={<span className="muted">from the nightly stats (02:35 Dhaka)</span>}>
              <div className="bars" role="img" aria-label="Money collected per day">
                {daily.map((x) => (
                  <div key={x.day} title={`${x.day}: ${taka(x.collected)} collected, MRR ${taka(x.mrr)}, ${x.paying} paying`}
                    style={{ height: `${Math.round((Number(x.collected) / maxPaid) * 100)}%` }} />
                ))}
              </div>
            </Card>
          )}
        </div>

        <div className="side-col">
          <Card title="Institutions by status" actions={<a href="/console">All</a>}>
            <ul className="list">
              {byStatus.map(([s, c]) => (
                <li key={s}>
                  <a href={`/console?status=${s}`} style={{ width: 120 }}><Pill tone={statusTone(s)}>{statusLabel(s)}</Pill></a>
                  <div className="grow"><div className="meter"><span style={{ width: `${Math.round((c / total) * 100)}%` }} /></div></div>
                  <strong style={{ width: 40, textAlign: 'right' }}>{num(c)}</strong>
                </li>
              ))}
            </ul>
          </Card>

          <Card title="Usage">
            <dl className="kv">
              <dt>Staff today</dt><dd>{num(d.usage.dau)}</dd>
              <dt>This week</dt><dd>{num(d.usage.wau)}</dd>
              <dt>This month</dt><dd>{num(d.usage.mau)}</dd>
              <dt>SMS sent</dt><dd>{num(d.usage.sms)}</dd>
              <dt>AI runs</dt><dd>{num(d.usage.ai_runs)} · ${d.usage.ai_cost_usd}</dd>
            </dl>
          </Card>

          {rev && (
            <Card title="Money">
              <dl className="kv">
                <dt>Open invoices</dt><dd><a href="/console/billing?status=open">{rev.open.count} · {taka(rev.open.total)}</a></dd>
                <dt>Past due</dt><dd><a href="/console?status=past_due">{rev.past_due} institutions</a></dd>
                <dt>Refunded</dt><dd>{taka(rev.refunded)}</dd>
                <dt>Written off</dt><dd>{taka(rev.written_off)}</dd>
                {rev.mrr_then != null && <><dt>MRR {n} days ago</dt><dd>{taka(rev.mrr_then)}</dd></>}
              </dl>
            </Card>
          )}

          <Card title="System health">
            <dl className="kv">
              <dt>Open crashes</dt><dd><Link href="/console/crashes">{d.health.open_crashes}</Link></dd>
              <dt>Open topics</dt><dd><Link href="/console/support">{d.health.open_topics}</Link></dd>
              <dt>Dead webhooks (24 h)</dt><dd>{d.health.dead_webhooks_24h}</dd>
              <dt>SMS failed</dt><dd>{d.health.sms_failed}</dd>
              <dt>Cron failures (24 h)</dt><dd className={d.health.cron_failures.length ? 'error' : undefined}>
                {d.health.cron_failures.reduce((a, c) => a + c.failures, 0)}</dd>
            </dl>
          </Card>
        </div>
      </div>
    </main>
  );
}
