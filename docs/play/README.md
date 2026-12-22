# Google Play: assets and listing drafts

Files here are for the Play Console store listing (D299). They are made from the app mark (white graduation cap on `#2A47B8`).

| File | Use |
|---|---|
| `icon-512.png` | App icon, 512 × 512, full square (Play rounds the corners) |
| `feature-graphic-1024x500.png` | Feature graphic |

Phone screenshots: take them from the app on a phone (at least 2, 16:9 or 9:16). The Roborazzi shots in CI artifacts are sample screens and may also be used.

## Listing drafts

**App name:** Admission Tracker

**Short description (80 characters max)**
- EN: Track admission leads, calls and follow-ups for your school or college.
- BN: স্কুল-কলেজের ভর্তির লিড, কল আর ফলো-আপ এক জায়গায়।

**Full description (EN)**
Admission Tracker helps schools, colleges and coaching centres turn enquiries into admissions.
- Add leads by hand, from forms, CSV or the phone book, and see them on a list or a pipeline board.
- Call from the app, write the result after the call and set the next call; reminders come on time.
- Optional call log sync matches calls to leads (only hashed numbers leave the phone; the institution decides).
- Admissions, papers, fees and receipts, seats per section, reports and a team leaderboard.
- Bangla and English, light and dark mode.

**Full description (BN)**
Admission Tracker দিয়ে স্কুল, কলেজ আর কোচিং সেন্টার খোঁজখবরকে ভর্তিতে বদলায়।
- লিড হাতে, ফর্ম, CSV বা ফোনবুক থেকে যোগ করুন; লিস্ট বা পাইপলাইন বোর্ডে দেখুন।
- অ্যাপ থেকে কল করুন, কলের পর ফলাফল লিখুন, পরের কল ঠিক করুন; সময়মতো রিমাইন্ডার আসে।
- চাইলে কল লগ সিঙ্ক: কল আপনাআপনি লিডের সাথে মেলে (ফোন থেকে শুধু নম্বরের হ্যাশ যায়; প্রতিষ্ঠান ঠিক করে)।
- ভর্তি, কাগজপত্র, ফি ও রসিদ, সেকশনের আসন, রিপোর্ট আর টিম লিডারবোর্ড।
- বাংলা ও ইংরেজি, লাইট ও ডার্ক মোড।

Privacy policy text and the Data safety answers: `data-safety.md` (D304).

## Call log permission (decision: keep it, D299)

`READ_CALL_LOG` stays in the Play build. Play Console → App content → **Sensitive permissions → Call log**:
- Core use: a CRM for admission offices; call log sync links the counsellor's calls with their leads.
- It is off until the institution allows it, asked only after the in-app disclosure, and only SHA-256 hashes of Bangladesh mobile numbers leave the phone (D79, D85).
- Attach a short screen recording: More → Call log sync → disclosure → Allow → a call shows on the lead.

If Play refuses the declaration, the fallback is a Play build without the permission (the spec's "Google Play policy" item for call log sync, option A).

## Data safety: account deletion link

Play Console → App content → **Data safety** → "Delete account URL": `https://<web domain>/delete-account` (D300). The privacy policy URL is `https://<web domain>/privacy`. Deploy `platform-web` and run db-deploy before entering them.
