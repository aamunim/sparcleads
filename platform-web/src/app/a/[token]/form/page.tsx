import type { Metadata } from 'next';
import { PageLangProvider, PageLangSwitch } from '@/components/PageLang';
import { getPageLang } from '@/lib/pageLangServer';
import { say } from '@/lib/pageLang';
import { formError } from '@/lib/selfService';
import { loadForm } from '../actions';
import SelfFormView from './SelfFormView';

type Props = { params: Promise<{ token: string }> };

export const metadata: Metadata = {
  title: 'আবেদন ফর্ম · Application form',
  robots: { index: false, follow: false },
  referrer: 'no-referrer',
};

// The applicant fills in the rest of the form (spec §6.4.4 2, D316). Opens only in an unlocked browser.
export default async function SelfFormPage({ params }: Props) {
  const { token } = await params;
  const [form, lang] = await Promise.all([loadForm(token), getPageLang()]);
  const w = say(lang);
  return (
    <main lang={lang} style={{ maxWidth: 520 }}><PageLangProvider lang={lang}>
      <p>
        <a href={`/a/${encodeURIComponent(token)}`}>{w('‹ আমার আবেদন', '‹ My application')}</a>
        <PageLangSwitch style={{ float: 'right' }} />
      </p>
      <h1 style={{ fontSize: 22 }}>{w('আবেদন ফর্ম', 'Application form')}</h1>
      {form.ok ? <SelfFormView token={token} form={form} /> : <p>{formError(form.error, lang)}</p>}
    </PageLangProvider></main>
  );
}
