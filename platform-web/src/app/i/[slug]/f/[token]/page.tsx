import type { Metadata } from 'next';
import { notFound } from 'next/navigation';
import { isValidSlug } from '@/lib/publicPath';
import { fetchFeedbackInfo, institutionName, TEXT } from '@/lib/feedbackForm';
import FeedbackForm from './FeedbackForm';

type Props = { params: Promise<{ slug: string; token: string }> };

// Public pages are not for search engines and carry no analytics (spec §0.8, §2.59 review).
export const metadata: Metadata = { robots: { index: false, follow: false }, title: 'মতামত · Feedback' };

function Message({ bn, en }: { bn: string; en: string }) {
  return (
    <main lang="bn" style={{ maxWidth: 480, margin: '0 auto' }}>
      <h1>{bn}</h1>
      <p lang="en">{en}</p>
    </main>
  );
}

// The applicant feedback page (§2.59 E): /i/<slug>/f/<token>.
export default async function FeedbackPage({ params }: Props) {
  const { slug, token } = await params;
  if (!isValidSlug(slug)) notFound();
  const info = await fetchFeedbackInfo(token);
  if (!info) return <Message bn="পাতাটি এখন খোলা যাচ্ছে না। একটু পরে আবার চেষ্টা করুন।" en="This page cannot load right now. Please try again later." />;
  if (info.state === 'done') return <Message bn={TEXT.bn.done} en={TEXT.en.done} />;
  if (info.state === 'expired') return <Message bn={TEXT.bn.expired} en={TEXT.en.expired} />;
  if (info.state !== 'open') return <Message bn={TEXT.bn.invalid} en={TEXT.en.invalid} />;
  return (
    <main style={{ maxWidth: 480, margin: '0 auto' }}>
      <header style={{ background: '#1f6f4a', color: '#fff', padding: '12px 16px', margin: '-8px -8px 12px' }}>
        <strong>{institutionName(info, info.lang ?? 'bn')}</strong>
      </header>
      <FeedbackForm token={token} info={info} />
    </main>
  );
}
