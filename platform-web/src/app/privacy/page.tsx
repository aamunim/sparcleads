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
      <p className="muted">Admission Tracker · last updated 24 December 2026</p>

      <h2>Who we are</h2>
      <p>
        Admission Tracker is an app and website{PUBLISHER ? ` by ${PUBLISHER}` : ''} used by schools, colleges, coaching centres and
        other institutions to follow up people who ask about admission. Accounts are for the institution&apos;s staff,
        who are invited by the institution. The app is not for children. Each institution decides what it records about
        its applicants; we run the service for it. This policy covers the app, the website for staff and the pages an
        applicant opens.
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
        <li>
          <strong>Microphone:</strong> only while you record a voice note yourself. It stops when you leave the app or a
          call comes in. The recording waits on your phone until it has been sent, and is then removed from it. Phone
          calls are never recorded.
        </li>
      </ul>
      <p>
        Pictures and files are taken only from the ones you choose; a file you add to an email is kept with that email, and a
        photo is taken with your phone&apos;s own camera app. Fingerprint or face unlock is checked by your phone; we never
        receive it. The app does not read your location or SMS.
      </p>

      <h2>Applicants and guardians</h2>
      <p>
        An institution records applicants and their guardians: names, phone numbers, email, area, studies, notes, call
        results, tests, admissions and fee payments. Staff can also keep a spoken note about an applicant, its written
        text, and photos, PDFs or audio files, such as papers. This information belongs to the institution. Ask that institution to
        see, correct or delete it. It comes from:
      </p>
      <ul>
        <li>the institution&apos;s staff, and people who refer an applicant;</li>
        <li>the institution&apos;s admission form on our website;</li>
        <li>
          only if the institution connects them: a form you filled in on Facebook, a Google Sheet (for example the answers
          to a Google Form), or the institution&apos;s own website or software.
        </li>
      </ul>

      <h2>Voice notes and files</h2>
      <ul>
        <li>
          Staff who can see the applicant can play a voice note. A deleted voice note can be brought back for 30 days, then
          its audio is removed.
        </li>
        <li>
          Only if the institution turns on transcripts, the audio is sent to ElevenLabs, which turns speech into text. The
          text is kept with the voice note.
        </li>
        <li>
          Files on an applicant can be added only when the institution has connected its own Google Drive. A file passes
          through our server and is then kept in that Drive, in a folder with the applicant&apos;s name and the last four
          digits of the phone number, or the student ID. The institution decides who else can open that Drive.
        </li>
        <li>
          In that Google account we can see and change only the folders and files this service made itself. We use this
          access only to save, show and remove these files, and keep the account&apos;s email address and the permission
          until the institution disconnects. We do not use it for advertising or to train AI, and our support staff open these files only
          with the institution&apos;s permission. Our use of
          information received from Google follows the{' '}
          <a href="https://developers.google.com/terms/api-services-user-data-policy">Google API Services User Data Policy</a>,
          including the Limited Use requirements.
        </li>
        <li>
          A removed file goes to the bin of that Drive, where Google keeps it for up to 30 days. After disconnecting, files
          stay in the institution&apos;s Drive.
        </li>
      </ul>

      <h2>The applicant&apos;s own pages</h2>
      <p>
        An institution can send an applicant a private link. Anyone who has the link can see the first name, course and
        steps, unless the institution asks for a code first; the rest opens only with a code sent to the applicant&apos;s
        phone. There the applicant can fill in the form, send photos or PDFs of papers, book a test, accept or decline an
        offer, pay and open receipts. Do not share the link.
      </p>
      <ul>
        <li>We keep what you write and send, and give it to the institution.</li>
        <li>
          We keep when the link was opened, which number the code went to and the kind of browser. With an accepted offer we
          keep the name you typed, the time and the conditions you accepted.
        </li>
        <li>
          If the institution asks for feedback after a visit or a test, your answer goes to the institution. You do not have
          to answer.
        </li>
        <li>
          When you pay online, you pay on the page of the payment company (bKash, Nagad or SSLCommerz). We never see your
          PIN, password or card number; we keep the amount, the time and the payment&apos;s reference.
        </li>
      </ul>

      <h2>Messages to applicants</h2>
      <p>
        Messages are sent by the institution, by SMS, WhatsApp or email. We keep what was sent and whether it arrived, and
        replies to an SMS for up to 90 days. If the institution turns it on, we also see whether an email sent to many
        people was opened or a link in it was pressed. You can stop messages: use the link in the message, reply with a stop
        word where replies are possible, or tell the institution. We keep your number or address on the stop list, so that
        nothing more is sent.
      </p>

      <h2>Cookies</h2>
      <p>
        The website uses only what it needs to work: to keep staff signed in, to keep an applicant&apos;s page open for a day
        after the code, and to remember the language, colours and columns you chose. Your browser also keeps your email if
        you tick &ldquo;remember&rdquo; at sign-in. There are no advertising or tracking cookies.
      </p>

      <h2>Who can see it</h2>
      <p>
        People in your institution, as their role allows. Our support staff only with the institution&apos;s permission,
        and every such access is logged.
      </p>

      <h2>Companies that process it for us</h2>
      <p>
        Always: hosting of the database and files (Supabase) and of the website (Vercel), and Google Firebase for
        notifications. Only if the institution turns them on:
      </p>
      <ul>
        <li>the SMS and email companies it chooses;</li>
        <li>payment companies: bKash, Nagad or SSLCommerz;</li>
        <li>
          AI services (Anthropic or Google) that help with summaries and suggestions. Phone numbers and email addresses are
          hidden from them;
        </li>
        <li>ElevenLabs, for the written text of voice notes. It gets the audio as it was spoken;</li>
        <li>the institution&apos;s own Google Drive, for files on applicants;</li>
        <li>
          places the institution sends its own data to: a Google Sheet or its own software. What happens there is the
          institution&apos;s responsibility.
        </li>
      </ul>
      <p>
        The companies that work for us may use the data only to do this work. We do not sell data and do not use it for
        advertising. Some of these companies keep data outside Bangladesh.
      </p>

      <h2>How long we keep it</h2>
      <p>
        While the institution uses the service. When an institution closes its account it can download its data, and the
        data is then deleted on the schedule shown to it. Some things go sooner: a form sent on the website that did not
        become an applicant after 30 days, a deleted voice note after 30 days, codes sent by SMS after 7 days, and the record of a browser that opened an
        applicant&apos;s page 90 days after it ends.
      </p>

      <h2>Deleting your account</h2>
      <p>
        In the app: More → Delete my account. Your name, email, phone, photo and sign-in are deleted. Work you did for
        an institution (leads, calls, notes, payments) stays with it under &ldquo;Deleted user&rdquo;. Without the app,
        or if you can&apos;t sign in: <a href="/delete-account">delete your account on the web</a>.
      </p>

      <h2>Security</h2>
      <p>
        Data travels encrypted. You can turn on two-step sign-in and see and sign out the phones and browsers you are signed in on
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
          Admission Tracker অ্যাপ ও ওয়েবসাইট স্কুল, কলেজ, কোচিং ও অন্যান্য প্রতিষ্ঠান ভর্তি-আগ্রহীদের ফলো-আপে ব্যবহার করে। অ্যাকাউন্ট শুধু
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
          <li>
            <strong>মাইক্রোফোন:</strong> শুধু আপনি নিজে ভয়েস নোট রেকর্ড করার সময়। অ্যাপ থেকে বের হলে বা কল এলে রেকর্ড থেমে যায়।
            পাঠানো না হওয়া পর্যন্ত রেকর্ড ফোনে থাকে, তারপর ফোন থেকে মুছে যায়। ফোনের কল কখনো রেকর্ড হয় না।
          </li>
        </ul>
        <p>
          ছবি ও ফাইল শুধু আপনি যেগুলো বেছে নেন সেগুলোই নেওয়া হয়; নতুন ছবি তোলা হয় ফোনের নিজের ক্যামেরা অ্যাপে। অ্যাপ আপনার অবস্থান (location) বা SMS পড়ে না। আঙুলের ছাপ বা
          মুখ ফোনেই যাচাই হয়, আমরা পাই না।
        </p>
        <p>
          <strong>আবেদনকারী ও অভিভাবক:</strong> প্রতিষ্ঠান তাদের নাম, ফোন নম্বর, ইমেইল, এলাকা, পড়াশোনা, নোট, কলের ফলাফল,
          পরীক্ষা, ভর্তি ও ফি-র তথ্য রাখে। এগুলো আসে প্রতিষ্ঠানের কর্মী ও রেফারকারীর কাছ থেকে, আমাদের ওয়েবসাইটে প্রতিষ্ঠানের
          ভর্তি ফর্ম থেকে, আর প্রতিষ্ঠান যুক্ত করলে Facebook-এর ফর্ম, Google Sheet বা তাদের নিজের ওয়েবসাইট থেকে। তথ্য দেখতে,
          ঠিক করতে বা মুছতে সেই প্রতিষ্ঠানকে বলুন।
        </p>
        <p>
          <strong>ভয়েস নোট ও ফাইল:</strong> কর্মীরা আবেদনকারী সম্পর্কে মুখে বলা নোট, তার লেখা রূপ, আর কাগজের ছবি, PDF বা অডিও রাখতে
          পারে। আবেদনকারীকে যে কর্মী দেখতে পায় সে ভয়েস নোট শুনতে পারে; মুছলে ৩০ দিন পর্যন্ত ফেরানো যায়, তারপর অডিও মুছে যায়। প্রতিষ্ঠান
          &ldquo;ভয়েস নোট লেখা&rdquo; চালু করলেই কেবল অডিও ElevenLabs-এ যায়, তারা কথাকে লেখা বানায়।
        </p>
        <p>
          <strong>গুগল ড্রাইভ:</strong> প্রতিষ্ঠান নিজের Google Drive যুক্ত করলেই কেবল আবেদনকারীর ফাইল রাখা যায়। ফাইল আমাদের সার্ভার হয়ে
          সেই ড্রাইভে থাকে, আবেদনকারীর নাম ও ফোন নম্বরের শেষ চার সংখ্যা (বা শিক্ষার্থী আইডি) লেখা ফোল্ডারে। সেই ড্রাইভ আর কে খুলতে পারবে তা
          প্রতিষ্ঠান ঠিক করে। ঐ Google অ্যাকাউন্টে আমরা শুধু এই সেবার বানানো ফোল্ডার ও ফাইল দেখতে ও বদলাতে পারি, আর তা করি শুধু ফাইল রাখতে,
          দেখাতে ও সরাতে। বিজ্ঞাপনে বা AI শেখাতে এগুলো ব্যবহার করি না, আর আমাদের সাপোর্ট টিম ফাইল খোলে শুধু প্রতিষ্ঠানের অনুমতিতে। অ্যাকাউন্টের ইমেইল আর অনুমতি রাখা হয়
          বিচ্ছিন্ন করা পর্যন্ত। Google থেকে পাওয়া তথ্য আমরা{' '}
          <a href="https://developers.google.com/terms/api-services-user-data-policy">Google API Services User Data Policy</a>{' '}
          (Limited Use-সহ) মেনে ব্যবহার করি। সরানো ফাইল ড্রাইভের ট্র্যাশে সর্বোচ্চ ৩০ দিন থাকে। বিচ্ছিন্ন করলে ফাইল প্রতিষ্ঠানের ড্রাইভেই থেকে যায়।
        </p>
        <p>
          <strong>আবেদনকারীর নিজের পাতা:</strong> প্রতিষ্ঠান একটি ব্যক্তিগত লিংক পাঠাতে পারে। লিংক যার কাছে আছে সে প্রথম নাম,
          কোর্স আর ধাপ দেখতে পারে (প্রতিষ্ঠান আগেই কোড চাইলে তাও নয়); বাকিটা খোলে শুধু মোবাইলে পাঠানো কোড দিলে। তাই লিংকটি
          কাউকে দেবেন না। সেখানে যা লেখেন ও পাঠান (ফর্ম, কাগজের ছবি বা PDF, পরীক্ষার সময়, প্রস্তাবের উত্তর, মতামত) তা প্রতিষ্ঠান
          পায়। আমরা আরও রাখি লিংক কখন খোলা হয়েছে, কোড কোন নম্বরে গেছে আর কী ধরনের ব্রাউজার; প্রস্তাব নিলে আপনার লেখা নাম, সময়
          আর মেনে নেওয়া শর্ত। মতামত দেওয়া বাধ্যতামূলক নয়।
        </p>
        <p>
          <strong>অনলাইনে পরিশোধ:</strong> টাকা দেন পেমেন্ট কোম্পানির পাতায় (bKash, Nagad বা SSLCommerz)। আপনার পিন, পাসওয়ার্ড বা
          কার্ড নম্বর আমরা দেখি না; রাখি শুধু টাকার অঙ্ক, সময় আর লেনদেনের নম্বর।
        </p>
        <p>
          <strong>মেসেজ:</strong> SMS, WhatsApp ও ইমেইল পাঠায় প্রতিষ্ঠান। কী পাঠানো হয়েছে আর পৌঁছেছে কি না তা রাখা হয়; SMS-এর উত্তর
          থাকে সর্বোচ্চ ৯০ দিন। প্রতিষ্ঠান চালু করলে অনেকের কাছে একসাথে পাঠানো ইমেইল খোলা হয়েছে কি না বা লিংকে চাপ পড়েছে কি না
          তাও দেখা যায়। মেসেজ বন্ধ করতে মেসেজের লিংকে চাপুন, উত্তর দেওয়ার সুযোগ থাকলে বন্ধের শব্দ লিখে পাঠান, বা প্রতিষ্ঠানকে
          বলুন। আর যেন কিছু না যায়, সেজন্য আপনার নম্বর বা ইমেইল বন্ধের তালিকায় রাখা হয়।
        </p>
        <p>
          <strong>কুকি:</strong> ওয়েবসাইট শুধু কাজের জন্য দরকারি কুকি রাখে: কর্মীর সাইন-ইন, কোড দেওয়ার পর এক দিন আবেদনকারীর পাতা
          খোলা রাখা, আর বেছে নেওয়া ভাষা, রঙ ও কলাম। সাইন-ইনের সময় টিক দিলে ব্রাউজার আপনার ইমেইল মনে রাখে। বিজ্ঞাপন বা নজরদারির
          কোনো কুকি নেই।
        </p>
        <p>
          তথ্য দেখতে পান আপনার প্রতিষ্ঠানের লোক, ভূমিকা অনুযায়ী। সাপোর্ট টিম শুধু প্রতিষ্ঠানের অনুমতিতে দেখে, আর তা লগে
          থাকে। আমাদের হয়ে কাজ করে: ডাটাবেস ও ফাইলের হোস্টিং (Supabase), ওয়েবসাইটের হোস্টিং (Vercel), নোটিফিকেশনের জন্য Google
          Firebase, আর প্রতিষ্ঠান চালু করলে তাদের বাছাই করা SMS ও ইমেইল কোম্পানি, পেমেন্ট কোম্পানি (bKash, Nagad, SSLCommerz) আর
          AI সেবা (Anthropic বা Google; ফোন নম্বর ও ইমেইল লুকিয়ে), ভয়েস নোটের লেখার জন্য ElevenLabs (যা বলা হয়েছে হুবহু সেই অডিও পায়) আর প্রতিষ্ঠানের নিজের Google Drive। প্রতিষ্ঠান চাইলে নিজের তথ্য Google Sheet বা নিজের সফটওয়্যারেও পাঠাতে পারে; সেখানকার দায়িত্ব প্রতিষ্ঠানের। এসব
          কোম্পানির কেউ কেউ তথ্য বাংলাদেশের বাইরে রাখে। আমরা তথ্য বিক্রি করি না, বিজ্ঞাপনে ব্যবহার করি না।
        </p>
        <p>
          প্রতিষ্ঠান যতদিন সেবা ব্যবহার করে ততদিন তথ্য থাকে; অ্যাকাউন্ট বন্ধ করলে জানানো সময়সূচি অনুযায়ী মুছে যায়। কিছু জিনিস আগেই
          মোছে: ওয়েবসাইটের যে ফর্ম থেকে আবেদনকারী তৈরি হয়নি ৩০ দিন পর, মুছে দেওয়া ভয়েস নোট ৩০ দিন পর, SMS-এ পাঠানো কোড ৭ দিন পর, আর যে ব্রাউজারে আবেদনকারীর পাতা
          খোলা হয়েছিল তার রেকর্ড মেয়াদ শেষের ৯০ দিন পর।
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
