import type { Metadata } from 'next';
import { fetchPreview, joinView, PLAY_URL } from '@/lib/invitePreview';

export const metadata: Metadata = { title: 'Join · Admission Tracker' };
export const dynamic = 'force-dynamic';

type Props = { params: Promise<{ token: string }> };

// Opened from an invite link without the app (spec §1.29.4). With the app installed, Android App
// Links open the Join screen instead.
export default async function JoinPage({ params }: Props) {
  const { token } = await params;
  const view = joinView(await fetchPreview(token));
  return (
    <main>
      <h1>{view.titleEn}</h1>
      <p lang="bn">{view.titleBn}</p>
      <p>{view.bodyEn}</p>
      <p lang="bn">{view.bodyBn}</p>
      {view.ok && (
        <>
          <p>
            <a href={PLAY_URL} style={{ color: 'var(--accent)', fontWeight: 600 }}>
              Get the app on Google Play
            </a>
          </p>
          <p>After installing, open this link again, or type the code from your invite message.</p>
          <p lang="bn">অ্যাপ ইনস্টল করার পর লিংকটি আবার খুলুন, অথবা আমন্ত্রণ মেসেজের কোডটি লিখুন।</p>
        </>
      )}
    </main>
  );
}
