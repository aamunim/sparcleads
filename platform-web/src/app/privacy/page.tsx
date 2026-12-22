import type { Metadata } from 'next';

export const metadata: Metadata = { title: 'Privacy policy · Admission Tracker', robots: { index: true, follow: false } };

// The app's privacy policy (spec §1.7 §1.10, Google Play). Opened from More → Privacy policy.
// The text must stay in step with the permission explanations in the app (§1.7 §1.1 item 7) and with the
// Play Data safety answers in docs/play/data-safety.md (D304).

// Set these two on the web deployment: Play asks for the publisher's name and a way to write to them.
const PUBLISHER = process.env.NEXT_PUBLIC_PUBLISHER_NAME;
const EMAIL = process.env.NEXT_PUBLIC_PRIVACY_EMAIL;

export default function PrivacyPage() {
  return (
    <main>
      <h1>Privacy policy</h1>
      <p className="muted">Admission Tracker · last updated 22 December 2026</p>

      <h2>Who we are</h2>
      <p>
        Admission Tracker is an app{PUBLISHER ? ` by ${PUBLISHER}` : ''} used by schools, colleges, coaching centres and
        other institutions to follow up people who ask about admission. Accounts are for the institution&apos;s staff,
        who are invited by the institution. The app is not for children. Each institution decides what it records about
        its applicants; we run the service for it.
      </p>

      <h2>What we keep about staff</h2>
      <ul>
        <li>Your name, email, mobile and WhatsApp number, and your photo if you add one. People in your institution see your photo.</li>
        <li>The institutions you belong to, your role and your team.</li>
        <li>
          The phones you are signed in on: model, app version, an identifier for notifications and part of the internet
          address (never the full address).
        </li>
        <li>
          What you do in the app for your institution (calls, notes, visits, changes to leads) and how long the app was
          open, which your institution can see.
        </li>
        <li>Messages and screenshots you send to support, and crash reports.</li>
      </ul>

      <h2>What the app reads on your phone, and only when you allow it</h2>
      <ul>
        <li>
          <strong>Call log, for call log sync:</strong> the number, time, length and direction of calls with Bangladesh
          mobile numbers, also when the app is closed. The phone turns each number into a code before sending it. Only
          calls with your leads are kept; codes of other calls are kept for up to 15 days, in case the number becomes a
          lead. Calls are never recorded. It is off until your institution allows it, and you can turn it off at any
          time.
        </li>
        <li>
          <strong>Call log or phonebook, to add leads:</strong> when you open this screen the numbers in the list are
          sent to our server to show which of them are already leads. They are not saved. A name and number are saved
          only for the people you pick.
        </li>
        <li>
          <strong>Phone:</strong> to place a call when you press Call.
        </li>
        <li>
          <strong>Notifications:</strong> to tell you about leads, calls and hand overs.
        </li>
      </ul>
      <p>
        Pictures are taken only from the ones you choose. Fingerprint or face unlock is checked by your phone; we never
        receive it. The app does not read your location or SMS.
      </p>

      <h2>Applicants and guardians</h2>
      <p>
        An institution records applicants and their guardians: names, phone numbers, email, area, studies, notes, call
        results, admissions and fee payments. It may also collect them through its own forms. This information belongs
        to the institution. Ask that institution to see, correct or delete it. Messages to applicants are sent only by
        the institution, and people who ask to stop get no more messages.
      </p>

      <h2>Who can see it</h2>
      <p>
        People in your institution, as their role allows. Our support staff only with the institution&apos;s permission,
        and every such access is logged.
      </p>

      <h2>Companies that process it for us</h2>
      <p>
        Hosting of the database, files and website; Google Firebase for notifications; and, only if the institution
        turns them on, the SMS and email companies it chooses, payment services, and AI services (Anthropic or Google)
        that help with summaries and suggestions. Phone numbers and email addresses are hidden from the AI services.
        They may use the data only to do this work. We do not sell data and do not use it for advertising.
      </p>

      <h2>How long we keep it</h2>
      <p>
        While the institution uses the service. When an institution closes its account it can download its data, and the
        data is then deleted on the schedule shown to it.
      </p>

      <h2>Deleting your account</h2>
      <p>
        In the app: More → Delete my account. Your name, email, phone, photo and sign-in are deleted. Work you did for
        an institution (leads, calls, notes, payments) stays with it under &ldquo;Deleted user&rdquo;. Without the app,
        or if you can&apos;t sign in: <a href="/delete-account">delete your account on the web</a>.
      </p>

      <h2>Security</h2>
      <p>
        Data travels encrypted. You can turn on two-step sign-in and see and sign out the phones you are signed in on
        (More → Security).
      </p>

      <h2>Changes and questions</h2>
      <p>
        If this policy changes, the new one appears here with its date. Write to us from the app: More → Contact support
        {EMAIL ? (
          <>
            , or by email: <a href={`mailto:${EMAIL}`}>{EMAIL}</a>
          </>
        ) : null}
        .
      </p>

      <hr />
      <h1 lang="bn">গোপনীয়তা নীতি</h1>
      <div lang="bn">
        <p>
          Admission Tracker স্কুল, কলেজ, কোচিং ও অন্যান্য প্রতিষ্ঠান ভর্তি-আগ্রহীদের ফলো-আপে ব্যবহার করে। অ্যাকাউন্ট শুধু
          প্রতিষ্ঠানের আমন্ত্রিত কর্মীদের; অ্যাপটি শিশুদের জন্য নয়। আবেদনকারীদের তথ্য সংশ্লিষ্ট প্রতিষ্ঠানের; আমরা তাদের
          হয়ে সেবাটি চালাই।
        </p>
        <p>
          কর্মীদের যা রাখা হয়: নাম, ইমেইল, মোবাইল ও WhatsApp নম্বর, ছবি (দিলে), প্রতিষ্ঠান ও ভূমিকা, কোন ফোনে সাইন-ইন করা
          (মডেল, অ্যাপ সংস্করণ, নোটিফিকেশনের পরিচয়-সংকেত, ইন্টারনেট ঠিকানার একাংশ), প্রতিষ্ঠানের জন্য করা কাজ, অ্যাপ কতক্ষণ
          খোলা ছিল, সাপোর্টে পাঠানো লেখা ও স্ক্রিনশট, আর অ্যাপ বন্ধ হয়ে যাওয়ার রিপোর্ট।
        </p>
        <p>আপনার অনুমতি থাকলেই অ্যাপ ফোন থেকে পড়ে:</p>
        <ul>
          <li>
            <strong>কল লগ সিঙ্ক:</strong> বাংলাদেশি মোবাইল নম্বরের কলের নম্বর, সময়, দৈর্ঘ্য ও দিক, অ্যাপ বন্ধ থাকলেও।
            পাঠানোর আগে ফোনেই নম্বরটা সংকেতে বদলে যায়। শুধু আপনার লিডের কল রাখা হয়; অন্য কলের সংকেত সর্বোচ্চ ১৫ দিন থাকে।
            কোনো কল রেকর্ড হয় না।
          </li>
          <li>
            <strong>লিড যোগ করতে কল লগ বা ফোনবুক:</strong> স্ক্রিনটা খুললে তালিকার নম্বরগুলো সার্ভারে পাঠানো হয়, কোনগুলো আগে
            থেকেই লিড তা দেখাতে। সেগুলো সেভ করা হয় না। শুধু আপনি যাদের বেছে নেন তাদের নাম ও নম্বর সেভ হয়।
          </li>
          <li>
            <strong>ফোন ও নোটিফিকেশন:</strong> Call চাপলে কল করতে, আর লিড, কল ও হস্তান্তরের খবর দিতে।
          </li>
        </ul>
        <p>অ্যাপ আপনার অবস্থান (location) বা SMS পড়ে না। আঙুলের ছাপ বা মুখ ফোনেই যাচাই হয়, আমরা পাই না।</p>
        <p>
          তথ্য দেখতে পান আপনার প্রতিষ্ঠানের লোক, ভূমিকা অনুযায়ী। সাপোর্ট টিম শুধু প্রতিষ্ঠানের অনুমতিতে দেখে, আর তা লগে
          থাকে। আমাদের হয়ে কাজ করে: হোস্টিং, নোটিফিকেশনের জন্য Google Firebase, আর প্রতিষ্ঠান চালু করলে তাদের বাছাই করা
          SMS ও ইমেইল কোম্পানি, পেমেন্ট সেবা ও AI সেবা (Anthropic বা Google; ফোন নম্বর ও ইমেইল লুকিয়ে)। আমরা তথ্য বিক্রি
          করি না, বিজ্ঞাপনে ব্যবহার করি না।
        </p>
        <p>
          প্রতিষ্ঠান যতদিন সেবা ব্যবহার করে ততদিন তথ্য থাকে; অ্যাকাউন্ট বন্ধ করলে জানানো সময়সূচি অনুযায়ী মুছে যায়।
        </p>
        <p>
          অ্যাকাউন্ট মুছতে: অ্যাপে আরও → আমার অ্যাকাউন্ট মুছুন। নাম, ইমেইল, ফোন, ছবি ও সাইন-ইন মুছে যায়; প্রতিষ্ঠানের কাজ
          (লিড, কল, নোট, পেমেন্ট) &ldquo;মুছে ফেলা ব্যবহারকারী&rdquo; নামে থেকে যায়। অ্যাপ ছাড়া বা সাইন-ইন করতে না পারলে:
          <a href="/delete-account"> ওয়েব থেকে অ্যাকাউন্ট মুছুন</a>।
        </p>
        <p>
          তথ্য আনা-নেওয়া হয় এনক্রিপ্ট করে। প্রশ্ন থাকলে অ্যাপ থেকে লিখুন: আরও → সাপোর্টে লিখুন
          {EMAIL ? <>, অথবা ইমেইল করুন: <a href={`mailto:${EMAIL}`}>{EMAIL}</a></> : null}।
        </p>
      </div>
    </main>
  );
}
