import type { Metadata } from 'next';
import { cookies, headers } from 'next/headers';
import { PageLangProvider, PageLangSwitch } from '@/components/PageLang';
import { getPageLang } from '@/lib/pageLangServer';
import { nameIn, say } from '@/lib/pageLang';
import { allowLookup, docTypeName } from '@/lib/verifyDocument';
import { taka } from '@/lib/paymentLink';
import { dhakaDay, dhakaTime, feeHead, fetchSelf, sessionCookie, stepMark, testCalendar, todo } from '@/lib/selfService';
import CodeBox from './CodeBox';
import OfferBox from './OfferBox';
import PayButton from './PayButton';
import PaperList from './PaperList';
import TestList from './TestList';

type Props = { params: Promise<{ token: string }> };

// Not for search engines, and the token never leaves in a Referer header (spec §6.4.11).
export const metadata: Metadata = {
  title: 'আপনার আবেদন · Your application',
  robots: { index: false, follow: false },
  referrer: 'no-referrer',
};

function Inactive() {
  return (
    <main lang="bn">
      <h1>এই লিংকটি আর চালু নেই।</h1>
      <p>ভর্তি অফিস থেকে নতুন লিংক নিন।</p>
      <p lang="en">This link is no longer active. Ask the admission office for a new link.</p>
    </main>
  );
}

// The applicant's status page (spec §6.4.4: status, to do, papers, payment, contact).
export default async function SelfServicePage({ params }: Props) {
  const { token } = await params;
  const lang = await getPageLang();
  const w = say(lang);
  const h = await headers();
  const ip = (h.get('x-forwarded-for') ?? '').split(',')[0].trim() || 'unknown';
  if (!allowLookup(ip)) {
    return (
      <main lang={lang}>
        <h1>{w('অনেকবার চেষ্টা হয়েছে', 'Too many tries')}</h1>
        <p>{w('এক মিনিট পর আবার চেষ্টা করুন।', 'Try again in a minute.')}</p>
      </main>
    );
  }
  const session = (await cookies()).get(sessionCookie(token).name)?.value ?? null;
  const info = await fetchSelf(token, session, h.get('user-agent'));
  if (info === null) {
    return (
      <main lang={lang}>
        <h1>{w('সংযোগ করা যায়নি', 'No connection')}</h1>
        <p>{w('ইন্টারনেট দেখে আবার চেষ্টা করুন।', 'Check the internet and try again.')}</p>
      </main>
    );
  }
  if (!info.active) return <Inactive />;
  const college = info.short_name || info.institution;
  const tasks = todo(info, lang);
  const termsText = (lang === 'en' ? info.offer?.terms?.en || info.offer?.terms?.bn : info.offer?.terms?.bn || info.offer?.terms?.en) ?? '';
  const letter = info.offer?.letter && (
    <p>
      <a href={`/a/${token}/doc/offer`}>{w('ভর্তির প্রস্তাবপত্র দেখুন ›', 'See the offer letter ›')}</a>
    </p>
  );
  const terms = termsText && (
    <details open={!info.offer?.answer} style={{ margin: '12px 0' }}>
      <summary style={{ fontWeight: 600, padding: '6px 0' }}>{w('ভর্তির শর্ত', 'Conditions of admission')}</summary>
      <div style={{ whiteSpace: 'pre-line', lineHeight: 1.6, maxHeight: 320, overflowY: 'auto', border: '1px solid #8886', borderRadius: 8, padding: 12 }}>
        {termsText}
      </div>
    </details>
  );
  return (
    <main lang={lang} style={{ maxWidth: 520 }}><PageLangProvider lang={lang}>
      <header style={{ background: '#1f6f4a', color: '#fff', padding: '6px 16px', margin: '-8px -8px 12px', display: 'flex', justifyContent: 'space-between', alignItems: 'center' }}>
        <strong>{college}</strong>
        <PageLangSwitch />
      </header>
      <h1 style={{ fontSize: 22 }}>{w('আসসালামু আলাইকুম', 'Assalamu alaikum')}{info.first_name && `, ${info.first_name}`}</h1>
      {(info.course || info.year) && (
        <p>{[nameIn(lang, info.course), info.year].filter(Boolean).join(' · ')}</p>
      )}

      {info.need_code ? (
        <section>
          <p>{w('আপনার আবেদন দেখতে মোবাইলে পাঠানো কোডটি দিন।', 'To see your application, enter the code sent to your mobile.')}</p>
          <CodeBox token={token} targets={info.targets ?? []} />
        </section>
      ) : (
        <>
          {info.admitted ? (
            <section>
              <h2>{w('🎓 আপনার ভর্তি নিশ্চিত হয়েছে', '🎓 Your admission is confirmed')}</h2>
              {info.student_ref && <p>{w('আইডি', 'ID')}: {info.student_ref}</p>}
              <p>{w('ভর্তির পরের যেকোনো বিষয়ে প্রতিষ্ঠানের সাথে যোগাযোগ করুন।', 'For anything after the admission, contact the institution.')}</p>
            </section>
          ) : (
            tasks.length > 0 && (
              <section>
                <h2>{w('যা বাকি আছে', 'Still to do')}</h2>
                <ul>
                  {tasks.map((t) => (
                    <li key={t}>{t}</li>
                  ))}
                </ul>
              </section>
            )
          )}
          {(info.steps?.length ?? 0) > 0 && (
            <section>
              <h2>{w('আবেদনের ধাপ', 'Steps of your application')}</h2>
              <ol style={{ listStyle: 'none', padding: 0 }}>
                {info.steps!.map((s) => (
                  <li key={s.name} style={{ padding: '4px 0', fontWeight: s.state === 'current' ? 700 : 400 }}>
                    {stepMark(s.state)} {nameIn(lang, s)}
                  </li>
                ))}
              </ol>
            </section>
          )}
          {info.offer && (
            <section>
              <h2>{w('ভর্তির প্রস্তাব', 'Admission offer')}</h2>
              {info.offer.result === 'waitlist' ? (
                <p>{w('আপনি অপেক্ষমাণ তালিকায় আছেন। আসন খালি হলে অফিস জানাবে।', 'You are on the waiting list. The office will tell you when a seat is free.')}</p>
              ) : info.offer.answer === 'accepted' ? (
                <p>{w('আপনি প্রস্তাবটি নিয়েছেন ✓ এখন অফিস ভর্তির বাকি কাজ জানাবে।', 'You accepted the offer ✓ The office will tell you what comes next.')}</p>
              ) : info.offer.answer === 'declined' ? (
                <p>{w('আপনি প্রস্তাবটি ফিরিয়ে দিয়েছেন। মত বদলালে অফিসে কল করুন।', 'You declined the offer. If you change your mind, call the office.')}</p>
              ) : (
                <>
                  <p>
                    {w('🎉 আপনি ভর্তির জন্য নির্বাচিত হয়েছেন', '🎉 You are selected for admission')}{info.offer.test && ` (${info.offer.test})`}{w('।', '.')}
                    {dhakaDay(info.offer.confirm_by) &&
                      (info.offer.late
                        ? w(` উত্তর দেওয়ার শেষ দিন ছিল ${dhakaDay(info.offer.confirm_by)}। অফিসে কথা বলুন।`, ` The last day to answer was ${dhakaDay(info.offer.confirm_by, lang)}. Talk to the office.`)
                        : w(` ${dhakaDay(info.offer.confirm_by)}-এর মধ্যে উত্তর দিন।`, ` Answer by ${dhakaDay(info.offer.confirm_by, lang)}.`))}
                  </p>
                  {info.offer.fee != null && (
                    <p>
                      {w('ভর্তি ফি', 'Admission fee')}: {taka(info.offer.fee)}
                      {info.offer.discount != null && w(` (ছাড় ${taka(info.offer.discount)})`, ` (discount ${taka(info.offer.discount)})`)}
                    </p>
                  )}
                  {letter}
                  {terms}
                  {info.offer.can_answer && <OfferBox token={token} terms={!!termsText} />}
                </>
              )}
              {info.offer.answer === 'accepted' && (
                <>
                  {letter}
                  {terms}
                </>
              )}
            </section>
          )}
          {info.unlocked ? (
            <>
              {(info.tests?.length ?? 0) > 0 && (
                <section>
                  <h2>{w('ভর্তি পরীক্ষা', 'Admission test')}</h2>
                  <TestList
                    token={token}
                    tests={info.tests!.map((t) => ({
                      key: t.key,
                      name: t.name,
                      booked: t.booked
                        ? {
                            when: dhakaTime(t.booked.at, lang),
                            where: [t.booked.place, t.booked.room].filter(Boolean).join(' · '),
                            card: t.booked.card,
                            slot: t.booked.slot ?? null,
                            canChange: t.booked.can_change === true,
                            canCancel: t.booked.can_cancel === true,
                          }
                        : null,
                      calendar: testCalendar(t, college ?? ''),
                      slots: (t.slots ?? []).map((s) => ({ key: s.key, when: dhakaTime(s.at, lang), where: s.place ?? '', left: s.left })),
                    }))}
                  />
                </section>
              )}
              {info.form && (
                <section>
                  <h2>{w('আবেদন ফর্ম', 'Application form')}</h2>
                  <p>
                    {info.form === 'submitted' ? w('ফর্ম জমা হয়েছে ✓ ', 'The form is sent ✓ ') : ''}
                    <a href={`/a/${token}/form`}>
                      {info.form === 'submitted' ? w('ফর্ম দেখুন ›', 'See the form ›') : info.form === 'draft' ? w('ফর্ম শেষ করুন ›', 'Finish the form ›') : w('ফর্ম পূরণ করুন ›', 'Fill in the form ›')}
                    </a>
                  </p>
                </section>
              )}
              {(info.papers?.length ?? 0) > 0 && (
                <section>
                  <h2>{w('কাগজপত্র', 'Papers')}</h2>
                  <PaperList token={token} papers={info.papers!} />
                </section>
              )}
              {(info.documents?.length ?? 0) > 0 && (
                <section>
                  <h2>{w('রসিদ ও চিঠি', 'Receipts and letters')}</h2>
                  <ul>
                    {info.documents!.map((d) => (
                      <li key={d.key}>
                        <a href={`/a/${token}/doc/${d.key}`}>
                          {docTypeName(d.type)[lang === 'en' ? 0 : 1]} · {d.number}
                        </a>
                        {d.amount != null && ` · ${taka(d.amount)}`}
                        {dhakaDay(d.at) && ` · ${dhakaDay(d.at, lang)}`}
                      </li>
                    ))}
                  </ul>
                </section>
              )}
              {info.payment && (info.payment.token || info.payment.can_start) && (
                <section>
                  <h2>{w('পরিশোধ', 'Payment')}</h2>
                  <p>
                    {feeHead(info.payment.head, lang)}: {taka(info.payment.amount)}
                    {dhakaDay(info.payment.expires_at) && w(` · ${dhakaDay(info.payment.expires_at)} পর্যন্ত`, ` · until ${dhakaDay(info.payment.expires_at, lang)}`)}
                  </p>
                  {info.payment.token ? (
                    <p>
                      <a href={`/pay/${info.payment.token}`}>{w('পরিশোধের পাতা খুলুন ›', 'Open the payment page ›')}</a>
                    </p>
                  ) : (
                    <PayButton token={token} amount={taka(info.payment.amount)} />
                  )}
                </section>
              )}
            </>
          ) : (
            <section>
              <h2>{w('ফর্ম, কাগজপত্র, পরীক্ষা ও পরিশোধ', 'Form, papers, test and payment')}</h2>
              <p>{w('নিরাপত্তার জন্য মোবাইলে একটি কোড পাঠানো হবে।', 'For your safety we send a code to your mobile.')}</p>
              <CodeBox token={token} targets={info.targets ?? []} />
            </section>
          )}
        </>
      )}

      <section>
        <h2>{w('যোগাযোগ', 'Contact')}</h2>
        {info.counsellor && <p>{w('আপনার কাউন্সেলর', 'Your counsellor')}: {info.counsellor}</p>}
        {info.phone && (
          <p>
            <a href={`tel:${info.phone}`}>{w('📞 ভর্তি অফিসে কল করুন', '📞 Call the admission office')} ({info.phone})</a>
          </p>
        )}
        {info.address && <p>📍 {info.address}</p>}
      </section>
    </PageLangProvider></main>
  );
}
