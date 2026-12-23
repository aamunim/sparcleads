# প্রথমবার লাইভ করার গাইড (Go-live runbook)

এই গাইড ধরে ধাপে ধাপে এগোলে প্রথমবার Admission Tracker চালু হবে: সার্ভার (Supabase), পুশ নোটিফিকেশন (Firebase), Android অ্যাপ (সাইন করা APK), আর চাইলে ওয়েব কনসোল (Vercel)।

- **কোথায় কী বসাবেন:** সিক্রেটের নাম ও জায়গার পুরো তালিকা [`docs/secrets-register.md`](secrets-register.md)-এ আছে। এই গাইড বলে কোন ক্রমে কী করবেন।
- **সিক্রেট কোথায় রাখবেন না:** কোনো সিক্রেটের মান এই রিপোজিটরি, চ্যাট, issue, PR বা স্ক্রিনশটে দেবেন না। সরাসরি GitHub, Supabase, Firebase বা Vercel-এর ঘরে বসান।
- **সময়:** প্রথমবার সব মিলিয়ে ১.৫–৩ ঘণ্টা লাগতে পারে।

> **সংক্ষিপ্ত পথ (প্রথম দিনের জন্য সুপারিশ):**
> - একটাই Supabase প্রজেক্ট নিন, আর তাকে `db-production` হিসেবে ব্যবহার করুন।
> - Android অ্যাপ বানান GitHub Actions দিয়ে। তৈরি APK সরাসরি ফোনে ইনস্টল করুন; Play Store পরে।
> - ওয়েব কনসোল (Vercel) চাইলে পরে যোগ করবেন। প্রথম প্রতিষ্ঠান SQL দিয়েও বানানো যায় (ধাপ ৮-ক)।
> - staging আলাদা করে পরে যোগ করা যাবে।

---

## ০. শুরুর আগে

- [ ] **GitHub-এ খোলা PR আছে কি না দেখুন।**
  - CI সবুজ হলে আগে merge করুন। লাইভ করা হবে `main` থেকে।
  - সবুজ না হলে merge না করে বর্তমান `main` থেকেই লাইভ করতে পারেন।
- [ ] **হাতের কাছে রাখুন:**
  - একটা পাসওয়ার্ড ম্যানেজার, যেখানে সব সিক্রেট জমা রাখবেন;
  - Java থাকা একটা কম্পিউটার (keystore বানাতে `keytool` লাগবে);
  - একটা Android ফোন।

## ১. Supabase প্রজেক্ট

1. supabase.com-এ গিয়ে **New project** খুলুন।
   - Region: **Southeast Asia (Singapore)** (বাংলাদেশের সবচেয়ে কাছে)।
   - Database password: শক্ত একটা পাসওয়ার্ড দিন, আর পাসওয়ার্ড ম্যানেজারে রাখুন।
2. প্রজেক্ট তৈরি হলে **Project Settings → API** থেকে এগুলো লিখে রাখুন:
   - **Project URL**, যেমন `https://abcd1234.supabase.co`। এটা সিক্রেট নয়।
   - **anon public key**। এটাও সিক্রেট নয়।
   - **Project ref**, মানে URL-এর `abcd1234` অংশ।
   - **service_role key** কাউকে দেবেন না, কোথাও বসাবেন না। Edge Function-এ এটা নিজে থেকেই পাওয়া যায়।
3. **Database → Extensions**-এ এই চারটা চালু করুন। migration নিজেও চেষ্টা করে, তবু আগে চালু রাখা নিরাপদ:
   - `pg_cron`: রিমাইন্ডার, লাইফসাইকেল আর রাতের পরিষ্কারের কাজের জন্য;
   - `pg_net`: পুশ আর এক্সপোর্ট ফাংশন জাগানোর জন্য;
   - `pg_jsonschema`;
   - `pg_trgm`।

   > migration নিজেও `pg_cron` আর `pg_net` চালু করে, যদি Supabase-এ সেগুলো পাওয়া যায় (সাধারণত যায়)। আগে চালু রাখলে কোনো ঝুঁকি থাকে না। migration-এর পর **Database → Cron Jobs**-এ কাজগুলো দেখা যাবে (ধাপ ১০)।
4. **Authentication → Providers → Email**:
   - **Email** চালু রাখুন।
   - **Confirm email**-ও চালু রাখুন। প্রতিষ্ঠান খোলার আগে ইমেইল নিশ্চিত করা লাগে (ডিসিশন D36)।
5. **Authentication → URL Configuration**:
   - **Site URL**: ওয়েব থাকলে তার ঠিকানা, না থাকলে আপাতত `https://example.invalid` রাখুন।
   - **Redirect URLs**-এ যোগ করুন: `admissiontracker://auth`। এটা অ্যাপে ইমেইল নিশ্চিত করা আর পাসওয়ার্ড রিসেটের লিংকের জন্য লাগে।
6. **Authentication → Multi-Factor**: **TOTP** চালু করুন। প্ল্যাটফর্ম কনসোলে দুই-ধাপের লগইন বাধ্যতামূলক।
7. **ইমেইল পাঠানো (জোরালো সুপারিশ):** **Authentication → SMTP Settings**-এ নিজের SMTP দিন, যেমন Brevo, Resend বা Gmail Workspace।
   - Supabase-এর নিজের ইমেইল ঘণ্টায় মাত্র কয়েকটা পাঠায়, তাই নিশ্চিতকরণ ইমেইল না-ও পৌঁছাতে পারে।

## ২. ডাটাবেসে টেবিল ও নিয়ম বসানো (migrations)

পথ (ক) সহজ, আর পরেও এভাবেই চলবে।

**(ক) GitHub Actions দিয়ে (সুপারিশ)**

1. **Supabase-এ ডিপ্লয়ের জন্য টোকেন বানান:** Account → **Access Tokens** → নতুন টোকেন।
   - আদর্শ হলো শুধু ডিপ্লয়ের কাজের জন্য আলাদা একটা অ্যাকাউন্ট থেকে বানানো।
   - প্রথম দিনে নিজের অ্যাকাউন্ট থেকে বানালেও চলবে।
2. **GitHub-এ environment বানান:** রিপোজিটরি → **Settings → Environments → New environment** → নাম `db-production`।
   - এর **Environment secrets**-এ তিনটা যোগ করুন:
     - `SUPABASE_ACCESS_TOKEN`: ধাপ ১-এ বানানো টোকেন;
     - `SUPABASE_PROD_DB_PASSWORD`: ধাপ ১-এর database password;
     - `SUPABASE_PROD_REF`: project ref। **এটা Secret হিসেবেই দিন**, কারণ workflow এটা secrets থেকে পড়ে।
   - চাইলে **Required reviewers**-এ নিজেকে দিন।
3. **Workflow চালান:** **Actions → db-deploy → Run workflow**।
   - mode: `migrations-and-functions`।
   - **"A backup / PITR point exists from today"**-এ টিক দিন। প্রজেক্ট নতুন, হারানোর মতো কোনো ডেটা নেই।
4. সবুজ হলে দুটো জিনিস দেখে নিন:
   - **Summary**-তে সব migration-এর তালিকা;
   - `health` → 200।

**(খ) নিজের কম্পিউটার থেকে**

1. Supabase CLI ইনস্টল করুন।
2. রিপোজিটরির ভেতরে চালান: `supabase link --project-ref <ref>`, তারপর `supabase db push`।
3. ফাংশন ডিপ্লয় করুন: `for f in push-send export-worker sms-inbound health; do supabase functions deploy $f; done`।

## ৩. পুশ নোটিফিকেশন (Firebase)

1. **Firebase প্রজেক্ট আর অ্যাপ বানান:** console.firebase.google.com → **Add project**। তারপর **Add app → Android**:
   - package name: `com.sparcleads.admissiontracker`;
   - SHA-1 এখন না দিলেও চলবে।
2. **চারটা মান লিখে রাখুন।** `google-services.json` ডাউনলোড করুন, তবে **রিপোজিটরিতে রাখবেন না**। এর থেকে এই চারটা নিন; এগুলো সিক্রেট নয়, ধাপ ৬-এ লাগবে:
   - `api_key[0].current_key` → `FIREBASE_API_KEY`;
   - `client[0].client_info.mobilesdk_app_id` → `FIREBASE_APP_ID`;
   - `project_info.project_id` → `FIREBASE_PROJECT_ID`;
   - `project_info.project_number` → `FIREBASE_SENDER_ID`।
3. **সার্ভিস অ্যাকাউন্টের JSON নিন:** **Project settings → Service accounts → Generate new private key**। এই JSON **সিক্রেট**; শুধু ধাপ ৪-এ ব্যবহার করবেন।

## ৪. Supabase-এ ফাংশনের সিক্রেট ও Vault

1. **একটা দৈব (random) মান বানান:** টার্মিনালে `openssl rand -hex 32` চালান। এটা হবে `PUSH_SEND_SECRET`।
2. **Edge Function-এর সিক্রেট বসান:** Supabase → **Edge Functions → Secrets** (বা `supabase secrets set`):
   - `PUSH_SEND_SECRET`: উপরের মান;
   - `FCM_SERVICE_ACCOUNT_JSON`: ধাপ ৩-এর পুরো JSON, এক লাইনে।
3. **Vault-এ দুটো মান বসান:** Supabase → **Database → Vault → Add new secret**। নাম হুবহু এই দুটোই হতে হবে:
   - `project_url` = `https://<ref>.supabase.co`;
   - `push_send_secret` = উপরের একই `PUSH_SEND_SECRET` মান।

   > এগুলো না থাকলেও অ্যাপ চলবে। তখন নোটিফিকেশন শুধু অ্যাপের ইনবক্সে দেখা যাবে, ফোনে পুশ আসবে না।

## ৫. Android সাইনিং কী (একবারই বানাতে হয়)

1. **কী বানান:** কম্পিউটারে চালান:
   ```
   keytool -genkeypair -v -keystore upload.jks -alias upload -keyalg RSA -keysize 2048 -validity 10000
   ```
   - পাসওয়ার্ড দুটো (keystore আর key) পাসওয়ার্ড ম্যানেজারে রাখুন।
   - **`upload.jks` ফাইলটা দুটো নিরাপদ জায়গায় অফলাইনে রাখুন।** হারালে Play-তে আপডেট দেওয়া কঠিন হয়ে যায়।
2. **base64 বানান:** `base64 -w0 upload.jks > upload.b64`। macOS-এ `base64 -i upload.jks -o upload.b64`।
3. **সার্টিফিকেটের SHA-256 দেখুন (ঐচ্ছিক, তবে ভালো):** `keytool -list -v -keystore upload.jks -alias upload` চালিয়ে "SHA256" লাইনের মানটা নিন।

## ৬. GitHub-এ Android build-এর সেটিং

**Settings → Environments → New environment** → `play-internal`।

**Environment secrets:**
- `ANDROID_KEYSTORE_BASE64`: `upload.b64` ফাইলের পুরো লেখা;
- `ANDROID_KEYSTORE_PASSWORD`;
- `ANDROID_KEY_ALIAS`: `upload`;
- `ANDROID_KEY_PASSWORD`।

**Environment variables** (Variables ট্যাব; এগুলো সিক্রেট নয়):
- `SUPABASE_URL`, `SUPABASE_ANON_KEY`: ধাপ ১ থেকে;
- `FIREBASE_API_KEY`, `FIREBASE_APP_ID`, `FIREBASE_PROJECT_ID`, `FIREBASE_SENDER_ID`: ধাপ ৩ থেকে;
- `ANDROID_UPLOAD_CERT_SHA256`: ধাপ ৫.৩-এর মান। ঐচ্ছিক; দিলে সাইন ঠিক আছে কি না যাচাই হয়;
- `APP_LINK_HOST`: ওয়েবের ডোমেইন, যেমন `app.example.com`। ঐচ্ছিক; না দিলে আমন্ত্রণের লিংক অ্যাপে সরাসরি খুলবে না, কোড দিয়ে যোগ দেওয়া যাবে।

## ৭. অ্যাপ বানানো ও ফোনে ইনস্টল

1. **Actions → android-release → Run workflow** → track: `internal`।
   - Play-এর সার্ভিস অ্যাকাউন্ট না থাকলে Play-তে আপলোড নিজে থেকেই বাদ যাবে; APK আর AAB artifact হিসেবে থাকবে।
2. শেষ হলে run-এর পাতায় **Artifacts → release-…** ডাউনলোড করুন। ভেতরে APK পাবেন।
3. APK ফোনে পাঠিয়ে ইনস্টল করুন। ফোন জিজ্ঞেস করলে "অজানা উৎস থেকে ইনস্টল" চালু করতে হবে।
4. অ্যাপ খুলে **"This build has no server address yet."** দেখালে ধাপ ৬-এর `SUPABASE_URL` / `SUPABASE_ANON_KEY` ঠিকমতো বসেনি।

## ৮. প্রথম অ্যাকাউন্ট ও প্রথম প্রতিষ্ঠান

1. অ্যাপে নিজের ইমেইল আর পাসওয়ার্ড দিয়ে **Sign up** করুন, তারপর ইমেইলের লিংকে নিশ্চিত করুন।
2. Supabase → **SQL Editor**-এ নিজেকে প্ল্যাটফর্ম মালিক বানান:
   ```sql
   insert into public.platform_admins (user_id, role, full_name)
   select id, 'owner', 'আপনার নাম' from auth.users where email = 'you@example.com';
   ```
3. প্রথম প্রতিষ্ঠান বানান। দুটো পথ আছে:

**(ক) SQL দিয়ে (ওয়েব ছাড়াই, সবচেয়ে দ্রুত)**

```sql
-- slug: ৩–৪০ অক্ষর, ছোট হাতের ইংরেজি, সংখ্যা ও ড্যাশ
with i as (
  insert into public.institutions (slug, name, status, trial_ends_at)
  values ('my-college', 'My College', 'active', null)
  returning id
)
insert into public.memberships (institution_id, user_id, role_key, joined_at)
select i.id, u.id, 'owner', now() from i, auth.users u where u.email = 'you@example.com';
```

- এরপর অ্যাপ বন্ধ করে আবার খুলুন। প্রতিষ্ঠানটা দেখাবে, আর আপনি হবেন Owner এবং account owner।
- ধাপ, সূত্র আর "এখন না"-র কারণগুলো নিজে থেকেই তৈরি হয়।
- কোর্স যোগ করুন অ্যাপেই: হোম → **⚙️ Settings: lists → Courses → ＋**। একই জায়গায় সূত্র, "এখন না"-র কারণ, ট্যাগ, লিডের ধরন আর পাইপলাইনের ধাপ সম্পাদনা করা যায়। ধাপের রং, তারিখ জিজ্ঞেস করা, নোট লাগবে কি না আর ক্রম (↑/↓) সবই এখান থেকে বদলায়।
- এই অংশ রাতের PR-এ এসেছে, তাই আগে PR merge করে নিতে হবে। তার আগে SQL দিয়েও কোর্স যোগ করা যায়:
  ```sql
  insert into public.courses (institution_id, name) select id, 'BBA' from public.institutions where slug = 'my-college';
  ```

**(খ) প্ল্যাটফর্ম কনসোল দিয়ে**

- এর জন্য ধাপ ৯-এর ওয়েব লাগবে।
- `/console`-এ লগইন করুন। দুই-ধাপের লগইনের জন্য authenticator অ্যাপ লাগবে।
- **New institution**-এ মালিকের ইমেইল দিন। মালিক আমন্ত্রণ পাবেন; লিংক বা কোড দিয়ে যোগ দেবেন।

**নিজে নিজে সাইন-আপ চালু করতে চাইলে (ঐচ্ছিক):**

```sql
update public.platform_config set value = 'true' where key = 'self_serve_signup';
```

### ৮-খ. কর্মী যোগ করা

- হোম → **👥 Members → ＋ Invite someone**। ভূমিকা (role) আর মেয়াদ বেছে নিন, তারপর **Create invite**।
- একটা ৮ অক্ষরের কোড আসবে। **Share** দিয়ে কর্মীকে পাঠান।
- কর্মী অ্যাপ ইনস্টল করে সাইন আপ করবেন, তারপর "আমন্ত্রণ কোড আছে?"-এ কোডটা দেবেন।
- এই অংশও রাতের PR-এ এসেছে।

## ৯. ওয়েব কনসোল (Vercel), ঐচ্ছিক

এগুলোর জন্য ওয়েব লাগে:
- প্ল্যাটফর্ম কনসোল (`/console`);
- আমন্ত্রণের পাতা (`/join/...`);
- পাবলিক পাতা (`/i/...`)।

ধাপ:
1. vercel.com-এ **Add New → Project** খুলুন, এই রিপো বেছে নিন।
   - Root Directory: `platform-web`।
   - Vercel-এর নিজের Git ডিপ্লয় `platform-web/vercel.json`-এ বন্ধ, কারণ ডিপ্লয় হয় GitHub Actions থেকে। খোলা থাকলে প্রতিটা push দিনের ১০০টা ডিপ্লয়ের (ফ্রি প্ল্যান) একটা খরচ করে।
2. Vercel → **Settings → Environment Variables**-এ যোগ করুন:
   - `NEXT_PUBLIC_SUPABASE_URL`;
   - `NEXT_PUBLIC_SUPABASE_ANON_KEY`।
   - `NEXT_PUBLIC_PUBLISHER_NAME` আর `NEXT_PUBLIC_PRIVACY_EMAIL`: প্রাইভেসি পাতায় দেখায়, Play Console এ দুটো চায় (`docs/play/data-safety.md`)।
3. GitHub → environment `web-production` বানান:
   - secret: `VERCEL_TOKEN`;
   - variables: `VERCEL_ORG_ID`, `VERCEL_PROJECT_ID`। এগুলো পাবেন Vercel project settings-এ, বা `vercel link` চালালে তৈরি হওয়া `.vercel/project.json`-এ।
4. **Actions → platform-web-deploy → Run workflow** → target: `production`।
5. Supabase-এ ঠিকানাগুলো যোগ করুন: ধাপ ১.৫-এর **Site URL** আর **Redirect URLs**-এ ওয়েবের ঠিকানা বসান।

6. **কনসোল → সেটিংস → অ্যাপ → ওয়েবসাইটের ঠিকানা**-য় ডোমেইনটা লিখে সেভ করুন (যেমন `app.example.org`)। SMS ও ইমেইলের সব লিংক এখান থেকে তৈরি হয়; না দিলে কোনো লিংক যাবে না।

## ১০. চালু হয়েছে কি না যাচাই (smoke test)

- [ ] **লগইন:** অ্যাপে লগইন করে প্রতিষ্ঠানে ঢুকতে পারছেন।
- [ ] **লিড যোগ:** হোম → **Leads → ＋** → নাম, ফোন আর কোর্স দিয়ে সেভ করুন। লিড পেজ খুলবে।
- [ ] **কলের পরের শিট:** লিড পেজে **📞 Call** চাপুন, ডায়াল প্যাড খুলবে। ফিরে এলে "কলটি কেমন হলো?" শিট আসবে; সেভ করলে "কল ও নোট"-এ দেখাবে।
- [ ] **পরের কল:** "পরের কল" ঠিক করুন। হোম → **Next calls**-এ লিডটা দেখাবে।
- [ ] **পুশ:** হোম → **Notifications → Send a test notification**। ধাপ ৩–৪ ঠিক থাকলে ফোনে পুশ আসবে।
- [ ] **ব্যাকগ্রাউন্ডের কাজ:** Supabase → **Database → Cron Jobs**-এ `follow-up-reminders`, `push-dispatch`, `subscription-lifecycle` ইত্যাদি দেখা যাচ্ছে।
- [ ] **সাইন-আউট:** সাইন-আউট করে আবার লগইন করা যাচ্ছে।

## ১১. এখনো যা চলবে না (যে সার্ভিস বা অংশ লাগবে)

| অংশ | কী লাগবে |
|---|---|
| SMS কোডে লগইন, ফোনে আমন্ত্রণ, ফর্মের OTP | প্ল্যাটফর্ম SMS কোম্পানি বাছাই (D7) |
| ইমেইলে আমন্ত্রণ, এক্সপোর্টের ইমেইল | প্ল্যাটফর্মের ইমেইল কী (`PLATFORM_EMAIL_*`)। Supabase-এর নিজের Auth ইমেইল (নিশ্চিতকরণ/রিসেট) SMTP থাকলে চলে |
| পাবলিক ফর্মে ক্যাপচা | `CAPTCHA_SECRET` (Stage 6) |
| Play Store-এ প্রকাশ | Play Console অ্যাকাউন্ট, প্রথম আপলোড হাতে, কল লগের **Permissions Declaration** (CRM কাজ), গোপনীয়তা নীতির পাতা। আইকন, ফিচার গ্রাফিক আর বিবরণের খসড়া: [`play/`](play/README.md) |
| SMS / হোয়াটসঅ্যাপ মেসেজ পাঠানো | Stage 5 (প্রতিষ্ঠান নিজের প্রোভাইডার দেবে) |
| লিড ভাগের নিয়ম আর ভূমিকার (role) অনুমতি সম্পাদনার স্ক্রিন | অ্যাপে এখনো নেই; আপাতত শুরুর মান দিয়ে চলবে |

## ১২. কিছু ভুল হলে

- **db-deploy লাল হলে:**
  - লগের শেষ ত্রুটিটা দেখুন।
  - নতুন প্রজেক্টে ভুল হলে প্রজেক্ট মুছে আবার শুরু করাই সবচেয়ে সহজ।
  - ডেটা থাকলে প্রতিটা migration-এর `supabase/rollback/` ফাইল আছে। স্পেক §0.12.8 দেখুন।
- **অ্যাপ বলছে "no server address":** ধাপ ৬-এর variables দেখে android-release আবার চালান।
- **পুশ আসে না:** তিনটা জিনিস মিলিয়ে দেখুন:
  - Vault-এর দুটো নাম হুবহু ঠিক আছে কি না;
  - `PUSH_SEND_SECRET` দুই জায়গায় একই কি না;
  - Firebase-এর চারটা variable ঠিক আছে কি না।
- **কোনো সিক্রেট ফাঁস হলে:** [`secrets-register.md`](secrets-register.md)-এর শুরুতে দেওয়া ক্রম মানুন: বাতিল (revoke) → নতুন মান বসান → আবার ডিপ্লয় → অডিট লগ দেখুন।
