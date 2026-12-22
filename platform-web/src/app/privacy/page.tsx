import type { Metadata } from 'next';

export const metadata: Metadata = { title: 'Privacy policy · Admission Tracker', robots: { index: true, follow: false } };

// The app's privacy policy (spec §1.7 §1.10, Google Play). Opened from More → Privacy policy.
// The text must stay in step with the permission explanations in the app (§1.7 §1.1 item 7).
export default function PrivacyPage() {
  return (
    <main>
      <h1>Privacy policy</h1>
      <p className="muted">Admission Tracker · last updated 10 December 2026</p>

      <h2>Who we are</h2>
      <p>
        Admission Tracker is used by schools, colleges and other institutions to follow up people who ask about
        admission. Each institution decides what it records about its applicants. We run the service for them.
      </p>

      <h2>What we keep about staff</h2>
      <p>
        Your name, email, mobile and WhatsApp number, the institutions you belong to and your role, the phones you
        are signed in on (model, app version and part of the internet address, never the full address), and what you
        do in the app for your institution: calls, notes, visits and changes to leads.
      </p>

      <h2>What the phone sends, and only when you allow it</h2>
      <ul>
        <li>
          <strong>Call log:</strong> the number, time and length of calls with Bangladesh mobile numbers, so they show on
          the matching lead and new callers can be followed up. Calls with other numbers are not sent.
        </li>
        <li>
          <strong>Contacts:</strong> only the people you pick to add as leads.
        </li>
        <li>
          <strong>Notifications:</strong> to tell you about leads, calls and hand overs.
        </li>
      </ul>
      <p>Before Android asks for any of these, the app explains what is read and why, and you can say no.</p>

      <h2>Applicants</h2>
      <p>
        Information about applicants and their guardians belongs to the institution that collected it. Ask that
        institution to see, correct or delete it. Messages to applicants are sent only by the institution, and people
        who ask to stop get no more messages.
      </p>

      <h2>Who can see it</h2>
      <p>
        People in your institution, as their role allows. Our support staff only with the institution&apos;s
        permission, and every such access is logged. We do not sell data or use it for advertising.
      </p>

      <h2>How long we keep it</h2>
      <p>
        While the institution uses the service. When an institution closes its account it can download its data, and
        the data is then deleted on the schedule shown to it.
      </p>

      <h2>Deleting your account</h2>
      <p>
        In the app: More → Delete my account. Your name, email, phone and sign-in are deleted. Work you did for an
        institution (leads, calls, notes, payments) stays with it under &ldquo;Deleted user&rdquo;. Without the app, or if
        you can&apos;t sign in: <a href="/delete-account">delete your account on the web</a>.
      </p>

      <h2>Security</h2>
      <p>
        Data travels encrypted. You can turn on two-step sign-in and see and sign out the phones you are signed in on
        (More → Security).
      </p>

      <h2>Questions</h2>
      <p>Write to us from the app: More → Contact support.</p>

      <hr />
      <h1 lang="bn">গোপনীয়তা নীতি</h1>
      <div lang="bn">
        <p>
          Admission Tracker স্কুল, কলেজ ও অন্যান্য প্রতিষ্ঠান ভর্তি-আগ্রহীদের ফলো-আপে ব্যবহার করে। আবেদনকারীদের
          তথ্য সংশ্লিষ্ট প্রতিষ্ঠানের; আমরা তাদের হয়ে সেবাটি চালাই।
        </p>
        <p>
          কর্মীদের যা রাখা হয়: নাম, ইমেইল, মোবাইল ও WhatsApp নম্বর, প্রতিষ্ঠান ও ভূমিকা, কোন ফোনে সাইন-ইন করা
          (মডেল, অ্যাপ সংস্করণ, ইন্টারনেট ঠিকানার একাংশ), আর প্রতিষ্ঠানের জন্য করা কাজ।
        </p>
        <p>
          আপনার অনুমতি থাকলেই ফোন পাঠায়: বাংলাদেশি মোবাইল নম্বরের সাথে কলের নম্বর, সময় ও দৈর্ঘ্য, যাতে মিলে যাওয়া লিডে দেখা যায়; আপনি যাদের লিড করেন শুধু সেই
          কন্টাক্ট। অনুমতি চাওয়ার আগে অ্যাপ কারণ বুঝিয়ে বলে, আপনি না বলতে পারেন।
        </p>
        <p>
          আমরা তথ্য বিক্রি করি না, বিজ্ঞাপনে ব্যবহার করি না। সাপোর্ট টিম শুধু প্রতিষ্ঠানের অনুমতিতে দেখে, আর তা
          লগে থাকে।
        </p>
        <p>
          অ্যাকাউন্ট মুছতে: অ্যাপে আরও → আমার অ্যাকাউন্ট মুছুন। নাম, ইমেইল, ফোন ও সাইন-ইন মুছে যায়; প্রতিষ্ঠানের
          কাজ (লিড, কল, নোট, পেমেন্ট) &ldquo;মুছে ফেলা ব্যবহারকারী&rdquo; নামে থেকে যায়। অ্যাপ ছাড়া বা সাইন-ইন করতে না পারলে:
          <a href="/delete-account"> ওয়েব থেকে অ্যাকাউন্ট মুছুন</a>।
        </p>
        <p>প্রশ্ন থাকলে অ্যাপ থেকে লিখুন: আরও → সাপোর্টে লিখুন।</p>
      </div>
    </main>
  );
}
