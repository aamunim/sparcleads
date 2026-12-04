import type { Metadata } from 'next';
import { notFound } from 'next/navigation';
import { isValidSlug } from '@/lib/publicPath';
import { fetchResults, resultsView, type ResultRow } from '@/lib/publicResults';

type Props = { params: Promise<{ slug: string; page?: string[] }> };

// Public pages are not for search engines (spec §0.8).
export const metadata: Metadata = { robots: { index: false, follow: false } };

function Rows({ rows, label, waiting }: { rows: ResultRow[]; label: string; waiting: boolean }) {
  return (
    <table style={{ borderCollapse: 'collapse', width: '100%', maxWidth: 420 }}>
      <thead>
        <tr>
          <th style={{ textAlign: 'left', padding: '4px 8px' }}>{waiting ? '#' : ''}</th>
          <th style={{ textAlign: 'left', padding: '4px 8px' }}>{label}</th>
        </tr>
      </thead>
      <tbody>
        {rows.map((r, i) => (
          <tr key={r.no} style={{ borderTop: '1px solid var(--border, #ddd)' }}>
            <td style={{ padding: '4px 8px' }}>{waiting ? (r.wait_no ?? i + 1) : (r.rank ?? i + 1)}</td>
            <td style={{ padding: '4px 8px', fontVariantNumeric: 'tabular-nums' }}>{r.no}</td>
          </tr>
        ))}
      </tbody>
    </table>
  );
}

// Public institution pages: the lottery result and merit list (/i/<slug>/results/<token>);
// apply, receipt check and the others arrive with their stages.
export default async function PublicInstitutionPage({ params }: Props) {
  const { slug, page } = await params;
  if (!isValidSlug(slug)) notFound();
  if (page?.[0] === 'results' && page.length === 2) {
    const data = await fetchResults(slug, page[1]);
    if (!data) notFound();
    const v = resultsView(data);
    return (
      <main>
        <p>{data.institution}</p>
        <h1>
          {v.heading} <span lang="bn">· {v.headingBn}</span>
        </h1>
        <p>{v.subtitle}</p>
        {v.deadline && (
          <p>
            Confirm admission by {v.deadline}. <span lang="bn">এই সময়ের মধ্যে ভর্তি নিশ্চিত করুন।</span>
          </p>
        )}
        <h2>
          Selected <span lang="bn">· নির্বাচিত</span> ({v.selected.length})
        </h2>
        <Rows rows={v.selected} label={`${v.numberLabel} · ${v.numberLabelBn}`} waiting={false} />
        {v.waitlist.length > 0 && (
          <>
            <h2>
              Waitlist <span lang="bn">· অপেক্ষমাণ</span> ({v.waitlist.length})
            </h2>
            <Rows rows={v.waitlist} label={`${v.numberLabel} · ${v.numberLabelBn}`} waiting />
          </>
        )}
      </main>
    );
  }
  return (
    <main>
      <h1>This page is not available yet</h1>
      <p lang="bn">এই পাতাটি এখনো চালু হয়নি।</p>
    </main>
  );
}
