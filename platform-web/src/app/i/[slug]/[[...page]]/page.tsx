import { notFound } from 'next/navigation';
import { isValidSlug } from '@/lib/publicPath';

type Props = { params: Promise<{ slug: string; page?: string[] }> };

// Public institution pages (apply, receipt check, …) arrive with their stages.
export default async function PublicInstitutionPage({ params }: Props) {
  const { slug } = await params;
  if (!isValidSlug(slug)) notFound();
  return (
    <main>
      <h1>This page is not available yet</h1>
      <p lang="bn">এই পাতাটি এখনো চালু হয়নি।</p>
    </main>
  );
}
