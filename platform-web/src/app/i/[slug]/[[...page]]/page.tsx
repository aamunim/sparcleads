import type { Metadata } from 'next';
import { notFound } from 'next/navigation';
import { isValidSlug } from '@/lib/publicPath';
import { fetchResults, resultsView, type ResultRow } from '@/lib/publicResults';
import { collegeName, fetchFormInfo, tabTitle, type FormInfo } from '@/lib/publicForm';
import AdmissionForm from './AdmissionForm';

type Props = {
  params: Promise<{ slug: string; page?: string[] }>;
  searchParams: Promise<{ ref?: string | string[] }>;
};

// The form pages: /refer/<code>, and /apply with an optional ?ref=<code>.
function formRoute(page: string[] | undefined, ref: string | undefined) {
  if (page?.[0] === 'refer' && page.length === 2) return { key: 'public_refer' as const, ref: page[1] };
  if (page?.[0] === 'apply' && page.length === 1) return { key: 'public_apply' as const, ref: ref ?? null };
  return null;
}

function firstRef(v: string | string[] | undefined): string | undefined {
  return Array.isArray(v) ? v[0] : v || undefined;
}

// Public pages are not for search engines (spec §0.8). The form pages name the inviter in the tab.
export async function generateMetadata({ params, searchParams }: Props): Promise<Metadata> {
  const robots = { index: false, follow: false };
  const { slug, page } = await params;
  const route = isValidSlug(slug) ? formRoute(page, firstRef((await searchParams).ref)) : null;
  if (!route) return { robots };
  const info = await fetchFormInfo(slug, route.key, route.ref);
  return info?.open ? { robots, title: tabTitle(info) } : { robots };
}

function Closed() {
  return (
    <main lang="bn">
      <h1>এই লিংকটি এখন কাজ করছে না</h1>
      <p>লিংকটি বন্ধ বা ভুল। কলেজে সরাসরি যোগাযোগ করুন।</p>
      <p lang="en">This link is switched off or not valid.</p>
    </main>
  );
}

function FormPage({ slug, info, refCode }: { slug: string; info: FormInfo; refCode: string | null }) {
  return (
    <main>
      <header style={{ background: '#1f6f4a', color: '#fff', padding: '12px 16px', margin: '-8px -8px 12px' }}>
        <strong>{collegeName(info)}</strong>
        {info.institution && info.institution !== collegeName(info) && <div style={{ opacity: 0.85 }}>{info.institution}</div>}
      </header>
      <AdmissionForm slug={slug} info={info} refCode={refCode} />
    </main>
  );
}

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
// the refer and apply forms (/refer/<code>, /apply); receipt check and others arrive with their stages.
export default async function PublicInstitutionPage({ params, searchParams }: Props) {
  const { slug, page } = await params;
  if (!isValidSlug(slug)) notFound();
  const route = formRoute(page, firstRef((await searchParams).ref));
  if (route) {
    const info = await fetchFormInfo(slug, route.key, route.ref);
    if (!info?.open) return <Closed />;
    return <FormPage slug={slug} info={info} refCode={info.inviter?.code ?? null} />;
  }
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
