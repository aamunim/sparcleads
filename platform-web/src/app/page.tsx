import type { Metadata } from 'next';
import Link from 'next/link';
import { PageLangProvider, PageLangSwitch } from '@/components/PageLang';
import { say } from '@/lib/pageLang';
import { getPageLang } from '@/lib/pageLangServer';
import s from './home.module.css';

export const metadata: Metadata = {
  title: 'Admission Tracker',
  description: 'ভর্তির লিড, কল আর ফলো-আপ এক জায়গায়। Admission leads, calls and follow-ups in one place.',
};

/** The app mark: the graduation cap of the app's icon. */
function Mark() {
  return (
    <span className={s.mark} aria-hidden="true">
      <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round">
        <path d="M21.42 10.922a1 1 0 0 0-.019-1.838L12.83 5.18a2 2 0 0 0-1.66 0L2.6 9.08a1 1 0 0 0 0 1.832l8.57 3.908a2 2 0 0 0 1.66 0z" />
        <path d="M22 10v6" />
        <path d="M6 12.5V16a6 3 0 0 0 12 0v-3.5" />
      </svg>
    </span>
  );
}

// The front page (D362): what this is, and the way in for an institution's staff.
export default async function Home() {
  const lang = await getPageLang();
  const t = say(lang);

  const steps: [string, string, string][] = [
    [t('শনিবার', 'Saturday'), t('মেলার ফর্ম থেকে লিড এল', 'A lead came in from the fair form'), t('নুসরাত, একাদশ বিজ্ঞান', 'Nusrat, Class 11 Science')],
    [t('রবিবার', 'Sunday'), t('প্রথম কল, আগ্রহী', 'First call, interested'), t('পরের কল বুধবার ঠিক হলো', 'Next call set for Wednesday')],
    [t('বুধবার', 'Wednesday'), t('ক্যাম্পাস ঘুরে গেল', 'Visited the campus'), t('কাগজপত্রের তালিকা দেওয়া হলো', 'Got the list of papers')],
    [t('পরের সপ্তাহ', 'Next week'), t('ভর্তি হলো', 'Admitted'), t('ফি জমা, রসিদ তৈরি', 'Fee paid, receipt made')],
  ];
  const parts: [string, string][] = [
    [t('লিড ও ফলো-আপ', 'Leads and follow-ups'), t('ফর্ম, CSV, ফোনবুক বা হাতে যোগ করা লিড, আর আজ কাকে কল করতে হবে তার তালিকা।', 'Leads from forms, CSV, the phone book or typed in, and a list of who to call today.')],
    [t('ভর্তি ও কাগজপত্র', 'Admissions and papers'), t('সেকশনের আসন, ভর্তি পরীক্ষা, মেধাতালিকা আর কোন কাগজ বাকি।', 'Seats per section, admission tests, merit lists and which papers are missing.')],
    [t('ফি ও রসিদ', 'Fees and receipts'), t('ভর্তির সময়ের ফি, ছাড়, কিস্তি আর রসিদ।', 'Admission fees, discounts, instalments and receipts.')],
    [t('রিপোর্ট', 'Reports'), t('কোন উৎস থেকে কত ভর্তি, কে কত কল করলেন, কোথায় লিড আটকে আছে।', 'Admissions by source, calls by person, and where leads get stuck.')],
  ];

  return (
    <PageLangProvider lang={lang}>
      <div className={s.page} lang={lang}>
        <header className={s.top}>
          <span className={s.brand}><Mark />Admission Tracker</span>
          <PageLangSwitch style={{ minHeight: 44, padding: '8px 12px' }} />
        </header>

        <main className={s.main}>
          <section className={s.hero}>
            <div>
              <h1 className={s.h1}>{t('ভর্তির প্রতিটা খোঁজ, ভর্তি পর্যন্ত', 'Follow every enquiry through to admission')}</h1>
              <p className={s.lead}>
                {t(
                  'স্কুল, কলেজ আর কোচিং সেন্টারের ভর্তি অফিসের জন্য। কে খোঁজ নিল, কে কল করল, পরের কল কবে: সব এক জায়গায়।',
                  'For the admission office of schools, colleges and coaching centres. Who asked, who called and when the next call is due, all in one place.',
                )}
              </p>
              <Link className={s.cta} href="/app">{t('লগইন করুন', 'Sign in')}</Link>
              <p className={s.hint}>{t('অ্যাপের ইমেইল আর পাসওয়ার্ড দিয়েই ঢুকবেন।', 'Use the same email and password as in the app.')}</p>
            </div>

            <figure className={s.trail}>
              <figcaption>{t('একটা লিডের পথ (নমুনা)', 'One lead, start to finish (sample)')}</figcaption>
              <ol>
                {steps.map(([day, what, note]) => (
                  <li key={what}>
                    <span className={s.day}>{day}</span>
                    <b>{what}</b>
                    <span className={s.note}>{note}</span>
                  </li>
                ))}
              </ol>
            </figure>
          </section>

          <section className={s.parts}>
            <h2>{t('যা যা করা যায়', 'What it does')}</h2>
            <dl>
              {parts.map(([name, text]) => (
                <div key={name}><dt>{name}</dt><dd>{text}</dd></div>
              ))}
            </dl>
          </section>

          <p className={s.applicant}>
            <b>{t('ভর্তির আবেদন করেছেন?', 'Applied for admission?')}</b>{' '}
            {t('প্রতিষ্ঠান আপনাকে যে লিংক পাঠিয়েছে, সেটা খুলুন। এখানে লগইন লাগবে না।', 'Open the link the institution sent you. You do not need to sign in here.')}
          </p>
        </main>

        <footer className={s.foot}>
          <Link href="/privacy">{t('গোপনীয়তা নীতি', 'Privacy policy')}</Link>
          <Link href="/delete-account">{t('অ্যাকাউন্ট মুছুন', 'Delete your account')}</Link>
          <Link href="/console">{t('প্ল্যাটফর্ম কনসোল', 'Platform console')}</Link>
        </footer>
      </div>
    </PageLangProvider>
  );
}
