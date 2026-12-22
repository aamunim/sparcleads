import Link from 'next/link';
import { ErrorNote } from '@/components/console/ui';
import { PrintButton } from '@/components/web/PrintButton';
import { taka } from '@/lib/consoleUi';
import { serverSupabase } from '@/lib/supabase/server';
import { isId } from '@/lib/webLeads';
import { timeZone } from '@/lib/webLookups';
import { getWebLang, getWebT, webState } from '@/lib/webSession';

type Receipt = {
  fields: string[]; footer: string; institute: string; address: string | null; phone: string | null; kind: string; receipt_no: string; void: boolean; void_reason: string | null;
  paid_at: string; student: string | null; student_ref: string | null; course: string | null; batch: string | null; amount: number; method: string; txn_id: string | null;
  college_receipt_no: string | null; note: string | null; received_by: string | null; total: number | null; paid_so_far: number; due: number | null;
};

/** One receipt, to read or print. Which lines it has is set in the app (Settings → Fees). */
export default async function ReceiptPage({ params, searchParams }: { params: Promise<{ id: string }>; searchParams: Promise<{ lead?: string }> }) {
  const { id } = await params;
  const { lead } = await searchParams;
  const state = await webState();
  const supabase = await serverSupabase();
  if (state.kind !== 'in' || !supabase) return null; // the layout says why
  const t = await getWebT();
  const lang = await getWebLang();
  if (!isId(id)) return <ErrorNote message="Payment not found." />;
  const [{ data, error }, tz] = await Promise.all([supabase.rpc('payment_receipt', { p_id: id }), timeZone(state.member.institution_id)]);
  if (error) return <ErrorNote message={error.message} />;
  const r = data as unknown as Receipt;
  const on = (k: string) => r.fields.includes(k);
  const rows: [string, string | null | false | undefined][] = [
    [t('Receipt no.'), r.receipt_no], [t('Date'), new Intl.DateTimeFormat(lang === 'bn' ? 'bn-BD-u-nu-latn' : 'en-GB', { dateStyle: 'long', timeStyle: 'short', timeZone: tz }).format(new Date(r.paid_at))], [t('Student'), r.student],
    [t('Student ID'), on('student_id') && r.student_ref], [t('Course'), on('course') && r.course], [t('Batch'), on('batch') && r.batch],
    [t('Paid by'), on('paid_by') && r.method], [t('Transaction ID'), on('txn') && r.txn_id], [t('Own receipt book no.'), on('college_receipt') && r.college_receipt_no],
    [t('Received by'), on('received_by') && r.received_by], [t('Note'), on('note') && r.note],
  ];
  const sums: [string, number | null][] = on('totals') && r.total !== null ? [[t('Full fee'), r.total], [t('Paid so far'), r.paid_so_far], [t('Due'), r.due]] : [];
  return (
    <main>
      <div className="row no-print">
        <PrintButton />
        {isId(lead) && <Link className="btn ghost" href={`/app/leads/${lead}`}>{t('Back to the lead')}</Link>}
      </div>
      <article className="receipt">
        <header>
          {on('institute') && <h1>{r.institute}</h1>}
          <p>{[on('address') && r.address, on('phone') && r.phone].filter(Boolean).join(' · ')}</p>
          <h2>{r.kind === 'refund' ? t('Refund receipt') : t('Money receipt')}</h2>
        </header>
        {r.void && <p role="status" className="void">{t('This receipt is void')}{r.void_reason && `: ${r.void_reason}`}</p>}
        <dl className="kv">{rows.map(([k, x]) => x && <div key={k} style={{ display: 'contents' }}><dt>{k}</dt><dd>{x}</dd></div>)}</dl>
        <p className="sum"><span>{r.kind === 'refund' ? t('Given back') : t('Amount')}</span> <b>{taka(r.amount)}</b></p>
        {sums.length > 0 && <dl className="kv sums">{sums.map(([k, x]) => <div key={k} style={{ display: 'contents' }}><dt>{k}</dt><dd>{taka(x ?? 0)}</dd></div>)}</dl>}
        <footer>{r.footer}</footer>
      </article>
    </main>
  );
}
