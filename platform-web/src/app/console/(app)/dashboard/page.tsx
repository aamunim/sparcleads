import { statusLabel } from '@/lib/console';
import { serverSupabase } from '@/lib/supabase/server';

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

const RANGES = [7, 30, 90];
const taka = (n: number) => Math.round(Number(n) || 0).toLocaleString('en-IN');

// Dashboard (§8.4.2): counts only, live. Dhaka days.
export default async function Dashboard({ searchParams }: { searchParams: Promise<{ days?: string }> }) {
  const { days } = await searchParams;
  const n = RANGES.includes(Number(days)) ? Number(days) : 30;
  const supabase = await serverSupabase();
  const { data, error } = await supabase!.rpc('platform_dashboard', { p_days: n });
  if (error) return <main><p role="alert" className="error">{error.message} <a href={`/console/dashboard?days=${n}`}>Retry</a></p></main>;
  const d = data as unknown as Dash;
  // Money needs billing or institutions.read; without it the tiles are left out.
  const { data: rv } = await supabase!.rpc('platform_revenue', { p_days: n });
  const rev = rv as unknown as Revenue | null;
  const maxPaid = Math.max(1, ...(rev?.daily ?? []).map((x) => Number(x.collected)));
  const max = Math.max(1, ...d.daily.map((x) => x.leads));
  const tile = (label: string, value: number | string, href?: string) => (
    <div className="tile" key={label}>
      <div className="muted">{label}</div>
      <strong>{href ? <a href={href}>{value}</a> : value}</strong>
    </div>
  );
  return (
    <main className="wide">
      <h1>Dashboard</h1>
      <p className="row">
        {RANGES.map((r) => (r === n ? <strong key={r}>{r} days</strong> : <a key={r} href={`/console/dashboard?days=${r}`}>{r} days</a>))}
      </p>
      <h2>Institutions</h2>
      <div className="tiles">
        {tile('Total', d.institutions.total, '/console')}
        {tile(`New in ${d.days} days`, d.institutions.new ?? 0)}
        {tile('Trials ending in 7 days', d.institutions.trials_ending ?? 0, '/console?status=trial')}
        {Object.entries(d.institutions.by_status).map(([s, c]) => tile(statusLabel(s), c, `/console?status=${s}`))}
      </div>
      <h2>Revenue</h2>
      <div className="tiles">
        {tile('MRR (৳)', d.revenue.mrr.toLocaleString('en-IN'))}
        {rev?.mrr_then != null && tile(`MRR ${d.days} days ago (৳)`, taka(rev.mrr_then))}
        {tile('Paying institutions', d.revenue.paying)}
        {rev && tile(`Collected in ${d.days} days (৳)`, taka(rev.collected), '/console/billing?status=paid')}
        {rev && tile(`Refunded (৳)`, taka(rev.refunded))}
        {rev && tile(`Written off (৳)`, taka(rev.written_off))}
        {rev && tile(`Open invoices (${rev.open.count})`, `৳${taka(rev.open.total)}`, '/console/billing?status=open')}
        {rev && tile(`Overdue (${rev.open.overdue})`, `৳${taka(rev.open.overdue_total)}`, '/console/billing?status=open')}
        {rev && tile('Past due institutions', rev.past_due, '/console?status=past_due')}
      </div>
      {rev && rev.daily.length > 0 && (
        <>
          <h3>Collected per day</h3>
          <div className="bars" role="img" aria-label="Money collected per day">
            {rev.daily.map((x) => (
              <div key={x.day} title={`${x.day}: ৳${taka(x.collected)} collected, MRR ৳${taka(x.mrr)}, ${x.paying} paying`}
                style={{ height: `${Math.round((Number(x.collected) / maxPaid) * 100)}%` }} />
            ))}
          </div>
          <p className="muted">From the nightly stats (02:35 Dhaka); today shows tomorrow.</p>
        </>
      )}
      <h2>Usage</h2>
      <div className="tiles">
        {tile('Staff today', d.usage.dau)}
        {tile('Staff this week', d.usage.wau)}
        {tile('Staff this month', d.usage.mau)}
        {tile('Leads created', d.usage.leads)}
        {tile('Admissions', d.usage.admissions)}
        {tile('SMS sent', d.usage.sms)}
        {tile('AI runs', d.usage.ai_runs)}
        {tile('AI cost (USD)', d.usage.ai_cost_usd)}
      </div>
      <h2>Health</h2>
      <div className="tiles">
        {tile('Open crashes', d.health.open_crashes, '/console/crashes')}
        {tile('Open support topics', d.health.open_topics, '/console/support')}
        {tile('Dead webhooks (24 h)', d.health.dead_webhooks_24h)}
        {tile(`SMS failed (${d.days} days)`, d.health.sms_failed)}
        {tile('Cron failures (24 h)', d.health.cron_failures.reduce((a, c) => a + c.failures, 0))}
      </div>
      {d.health.cron_failures.length > 0 && (
        <p className="error">{d.health.cron_failures.map((c) => `${c.job}: ${c.failures}`).join(' · ')}</p>
      )}
      <h2>Leads per day</h2>
      <div className="bars" role="img" aria-label="Leads created per day">
        {d.daily.map((x) => (
          <div key={x.day} title={`${x.day}: ${x.leads} leads, ${x.institutions} new institutions`}
            style={{ height: `${Math.round((x.leads / max) * 100)}%` }} />
        ))}
      </div>
    </main>
  );
}
