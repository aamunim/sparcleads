import type { Metadata } from 'next';
import { cookies, headers } from 'next/headers';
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
  title: 'আপনার আবেদন',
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
  const h = await headers();
  const ip = (h.get('x-forwarded-for') ?? '').split(',')[0].trim() || 'unknown';
  if (!allowLookup(ip)) {
    return (
      <main lang="bn">
        <h1>অনেকবার চেষ্টা হয়েছে</h1>
        <p>এক মিনিট পর আবার চেষ্টা করুন।</p>
      </main>
    );
  }
  const session = (await cookies()).get(sessionCookie(token).name)?.value ?? null;
  const info = await fetchSelf(token, session, h.get('user-agent'));
  if (info === null) {
    return (
      <main lang="bn">
        <h1>সংযোগ করা যায়নি</h1>
        <p>ইন্টারনেট দেখে আবার চেষ্টা করুন।</p>
      </main>
    );
  }
  if (!info.active) return <Inactive />;
  const college = info.short_name || info.institution;
  const tasks = todo(info);
  return (
    <main lang="bn" style={{ maxWidth: 520 }}>
      <header style={{ background: '#1f6f4a', color: '#fff', padding: '12px 16px', margin: '-8px -8px 12px' }}>
        <strong>{college}</strong>
      </header>
      <h1 style={{ fontSize: 22 }}>{info.first_name ? `আসসালামু আলাইকুম, ${info.first_name}` : 'আসসালামু আলাইকুম'}</h1>
      {(info.course || info.year) && (
        <p>{[info.course?.name_bn || info.course?.name, info.year].filter(Boolean).join(' · ')}</p>
      )}

      {info.need_code ? (
        <section>
          <p>আপনার আবেদন দেখতে মোবাইলে পাঠানো কোডটি দিন।</p>
          <CodeBox token={token} targets={info.targets ?? []} />
        </section>
      ) : (
        <>
          {info.admitted ? (
            <section>
              <h2>🎓 আপনার ভর্তি নিশ্চিত হয়েছে</h2>
              {info.student_ref && <p>আইডি: {info.student_ref}</p>}
              <p>ভর্তির পরের যেকোনো বিষয়ে প্রতিষ্ঠানের সাথে যোগাযোগ করুন।</p>
            </section>
          ) : (
            tasks.length > 0 && (
              <section>
                <h2>যা বাকি আছে</h2>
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
              <h2>আবেদনের ধাপ</h2>
              <ol style={{ listStyle: 'none', padding: 0 }}>
                {info.steps!.map((s) => (
                  <li key={s.name} style={{ padding: '4px 0', fontWeight: s.state === 'current' ? 700 : 400 }}>
                    {stepMark(s.state)} {s.name_bn || s.name}
                  </li>
                ))}
              </ol>
            </section>
          )}
          {info.offer && (
            <section>
              <h2>ভর্তির প্রস্তাব</h2>
              {info.offer.result === 'waitlist' ? (
                <p>আপনি অপেক্ষমাণ তালিকায় আছেন। আসন খালি হলে অফিস জানাবে।</p>
              ) : info.offer.answer === 'accepted' ? (
                <p>আপনি প্রস্তাবটি নিয়েছেন ✓ এখন অফিস ভর্তির বাকি কাজ জানাবে।</p>
              ) : info.offer.answer === 'declined' ? (
                <p>আপনি প্রস্তাবটি ফিরিয়ে দিয়েছেন। মত বদলালে অফিসে কল করুন।</p>
              ) : (
                <>
                  <p>
                    🎉 আপনি ভর্তির জন্য নির্বাচিত হয়েছেন{info.offer.test && ` (${info.offer.test})`}।
                    {dhakaDay(info.offer.confirm_by) &&
                      (info.offer.late
                        ? ` উত্তর দেওয়ার শেষ দিন ছিল ${dhakaDay(info.offer.confirm_by)}। অফিসে কথা বলুন।`
                        : ` ${dhakaDay(info.offer.confirm_by)}-এর মধ্যে উত্তর দিন।`)}
                  </p>
                  {info.offer.fee != null && (
                    <p>
                      ভর্তি ফি: {taka(info.offer.fee)}
                      {info.offer.discount != null && ` (ছাড় ${taka(info.offer.discount)})`}
                    </p>
                  )}
                  {info.offer.can_answer && <OfferBox token={token} />}
                </>
              )}
            </section>
          )}
          {info.unlocked ? (
            <>
              {(info.tests?.length ?? 0) > 0 && (
                <section>
                  <h2>ভর্তি পরীক্ষা</h2>
                  <TestList
                    token={token}
                    tests={info.tests!.map((t) => ({
                      key: t.key,
                      name: t.name,
                      booked: t.booked
                        ? {
                            when: dhakaTime(t.booked.at),
                            where: [t.booked.place, t.booked.room].filter(Boolean).join(' · '),
                            card: t.booked.card,
                            slot: t.booked.slot ?? null,
                            canChange: t.booked.can_change === true,
                            canCancel: t.booked.can_cancel === true,
                          }
                        : null,
                      calendar: testCalendar(t, college ?? ''),
                      slots: (t.slots ?? []).map((s) => ({ key: s.key, when: dhakaTime(s.at), where: s.place ?? '', left: s.left })),
                    }))}
                  />
                </section>
              )}
              {info.form && (
                <section>
                  <h2>আবেদন ফর্ম</h2>
                  <p>
                    {info.form === 'submitted' ? 'ফর্ম জমা হয়েছে ✓ ' : ''}
                    <a href={`/a/${token}/form`}>
                      {info.form === 'submitted' ? 'ফর্ম দেখুন ›' : info.form === 'draft' ? 'ফর্ম শেষ করুন ›' : 'ফর্ম পূরণ করুন ›'}
                    </a>
                  </p>
                </section>
              )}
              {(info.papers?.length ?? 0) > 0 && (
                <section>
                  <h2>কাগজপত্র</h2>
                  <PaperList token={token} papers={info.papers!} />
                </section>
              )}
              {(info.documents?.length ?? 0) > 0 && (
                <section>
                  <h2>রসিদ ও চিঠি</h2>
                  <ul>
                    {info.documents!.map((d) => (
                      <li key={d.key}>
                        <a href={`/a/${token}/doc/${d.key}`}>
                          {docTypeName(d.type)[1]} · {d.number}
                        </a>
                        {d.amount != null && ` · ${taka(d.amount)}`}
                        {dhakaDay(d.at) && ` · ${dhakaDay(d.at)}`}
                      </li>
                    ))}
                  </ul>
                </section>
              )}
              {info.payment && (info.payment.token || info.payment.can_start) && (
                <section>
                  <h2>পরিশোধ</h2>
                  <p>
                    {feeHead(info.payment.head)}: {taka(info.payment.amount)}
                    {dhakaDay(info.payment.expires_at) && ` · ${dhakaDay(info.payment.expires_at)} পর্যন্ত`}
                  </p>
                  {info.payment.token ? (
                    <p>
                      <a href={`/pay/${info.payment.token}`}>পরিশোধের পাতা খুলুন ›</a>
                    </p>
                  ) : (
                    <PayButton token={token} amount={taka(info.payment.amount)} />
                  )}
                </section>
              )}
            </>
          ) : (
            <section>
              <h2>ফর্ম, কাগজপত্র, পরীক্ষা ও পরিশোধ</h2>
              <p>নিরাপত্তার জন্য মোবাইলে একটি কোড পাঠানো হবে।</p>
              <CodeBox token={token} targets={info.targets ?? []} />
            </section>
          )}
        </>
      )}

      <section>
        <h2>যোগাযোগ</h2>
        {info.counsellor && <p>আপনার কাউন্সেলর: {info.counsellor}</p>}
        {info.phone && (
          <p>
            <a href={`tel:${info.phone}`}>📞 ভর্তি অফিসে কল করুন ({info.phone})</a>
          </p>
        )}
        {info.address && <p>📍 {info.address}</p>}
      </section>
    </main>
  );
}
