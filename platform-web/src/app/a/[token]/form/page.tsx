import type { Metadata } from 'next';
import { formError } from '@/lib/selfService';
import { loadForm } from '../actions';
import SelfFormView from './SelfFormView';

type Props = { params: Promise<{ token: string }> };

export const metadata: Metadata = {
  title: 'আবেদন ফর্ম',
  robots: { index: false, follow: false },
  referrer: 'no-referrer',
};

// The applicant fills in the rest of the form (spec §6.4.4 2, D316). Opens only in an unlocked browser.
export default async function SelfFormPage({ params }: Props) {
  const { token } = await params;
  const form = await loadForm(token);
  return (
    <main lang="bn" style={{ maxWidth: 520 }}>
      <p>
        <a href={`/a/${encodeURIComponent(token)}`}>‹ আমার আবেদন</a>
      </p>
      <h1 style={{ fontSize: 22 }}>আবেদন ফর্ম</h1>
      {form.ok ? <SelfFormView token={token} form={form} /> : <p>{formError(form.error)}</p>}
    </main>
  );
}
