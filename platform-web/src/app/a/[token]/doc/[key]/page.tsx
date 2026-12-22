import type { Metadata } from 'next';
import { cookies, headers } from 'next/headers';
import { renderSVG } from 'uqr';
import { allowLookup } from '@/lib/verifyDocument';
import { sessionCookie } from '@/lib/selfService';
import { docValues, fetchSelfDocument, fillText, tableRows, type DocBlock, type SelfDocument } from '@/lib/selfDocument';
import PrintButton from './PrintButton';

type Props = { params: Promise<{ token: string; key: string }> };

export const metadata: Metadata = {
  title: 'আপনার কাগজ',
  robots: { index: false, follow: false },
  referrer: 'no-referrer',
};

const SIZES: Record<string, number> = { title: 20, small: 12 };

function Block({ b, doc, v, verify }: { b: DocBlock; doc: SelfDocument; v: Record<string, string>; verify: string }) {
  const bn = doc.template.language !== 'en';
  switch (b.type) {
    case 'header':
      return (
        <div style={{ textAlign: 'center', borderBottom: '1px solid #999', paddingBottom: 6 }}>
          <strong style={{ fontSize: 21 }}>{v.institute}</strong>
          <div style={{ fontSize: 13 }}>{[v.address, v.office_phone].filter(Boolean).join(' · ')}</div>
        </div>
      );
    case 'text':
    case 'footer': {
      const s = fillText(b.text, v);
      const foot = b.type === 'footer';
      return s ? (
        <p
          style={{
            whiteSpace: 'pre-line',
            color: 'inherit',
            margin: '8px 0',
            fontSize: SIZES[b.size ?? ''] ?? (foot ? 12 : 15),
            fontWeight: b.bold ? 700 : 400,
            textAlign: (b.align ?? (foot ? 'center' : 'start')) as 'start' | 'center' | 'end',
            ...(foot ? { borderTop: '1px solid #999', paddingTop: 6 } : {}),
          }}
        >
          {s}
        </p>
      ) : null;
    }
    case 'table':
      return (
        <table style={{ display: 'table', width: '100%', borderCollapse: 'collapse', borderBottom: '1px solid #999', fontSize: 14 }}>
          <tbody>
            {tableRows(b.table, doc).map(([l, r, bold], i) => (
              <tr key={i} style={{ fontWeight: bold ? 700 : 400 }}>
                <td style={{ padding: '3px 0' }}>{l}</td>
                <td style={{ padding: '3px 0', textAlign: 'right' }}>{r}</td>
              </tr>
            ))}
          </tbody>
        </table>
      );
    case 'qr':
      return (
        <div style={{ textAlign: 'center', fontSize: 11 }}>
          {/* our own SVG of our own address */}
          <div style={{ width: 110, margin: '8px auto 0' }} dangerouslySetInnerHTML={{ __html: renderSVG(verify, { border: 1 }) }} />
          {bn ? 'যাচাই করতে স্ক্যান করুন' : 'Scan to verify'}
        </div>
      );
    case 'signature':
      return (
        <div style={{ width: '40%', margin: '40px 0 8px auto', borderTop: '1px solid #000', textAlign: 'center', fontSize: 12 }}>
          {bn ? 'স্বাক্ষর' : 'Signature'}
        </div>
      );
    default:
      return <div style={{ height: 14 }} />;
  }
}

// A receipt, letter or admit card of the applicant (spec §6.4.4 7). Needs the unlocked browser, like the papers.
export default async function SelfDocumentPage({ params }: Props) {
  const { token, key } = await params;
  const h = await headers();
  const ip = (h.get('x-forwarded-for') ?? '').split(',')[0].trim() || 'unknown';
  const session = (await cookies()).get(sessionCookie(token).name)?.value ?? null;
  const doc = allowLookup(ip) ? await fetchSelfDocument(token, session, key) : undefined;
  if (!doc) {
    return (
      <main lang="bn">
        <h1>{doc === null ? 'কাগজটি খোলা যাচ্ছে না' : 'সংযোগ করা যায়নি'}</h1>
        <p>{doc === null ? 'আবেদনের পাতায় গিয়ে মোবাইলের কোড দিন, তারপর আবার খুলুন।' : 'একটু পর আবার চেষ্টা করুন।'}</p>
        <p>
          <a href={`/a/${encodeURIComponent(token)}`}>আবেদনের পাতা ›</a>
        </p>
      </main>
    );
  }
  const v = docValues(doc);
  const verify = `https://${h.get('host') ?? ''}/v/${doc.verify_token}`;
  const width = doc.template.page === '80mm' ? 300 : doc.template.page === 'A4' ? 720 : 520;
  return (
    <main lang={doc.template.language === 'en' ? 'en' : 'bn'} style={{ maxWidth: width }}>
      <p className="no-print" lang="bn">
        <a href={`/a/${token}`}>‹ আবেদনের পাতা</a> <PrintButton />
      </p>
      {doc.status === 'void' && (
        <p style={{ textAlign: 'center', fontSize: 28, fontWeight: 700, color: '#b91c1c' }}>
          {doc.template.language === 'en' ? 'VOID' : 'বাতিল'}
        </p>
      )}
      {doc.template.blocks.map((b, i) => (
        <Block key={i} b={b} doc={doc} v={v} verify={verify} />
      ))}
    </main>
  );
}
