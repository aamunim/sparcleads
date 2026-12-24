# Secrets register

The list of every secret the project needs: its name, where it lives, who owns it and when it is rotated. Required by spec §0.12.10 E.3.

**This file never holds a secret value.** Only names, places, owners and dates. Values go straight into GitHub, Supabase or Google Cloud, never into the repository, chat, issues, PRs, logs or screenshots.

How to use it:
- Tick **Set** when the secret exists in its place (staging and production are separate rows where they differ).
- Fill **Owner** (the person responsible) and **Next rotation** (a date, `YYYY-MM-DD`).
- When someone with access leaves, rotate everything they could read and update the dates here.
- When a secret leaks: revoke it at the source → update it in GitHub / Supabase → redeploy → check the audit logs → note it in the incident log at the end of this file.

Legend for **When**: `S1` = needed to start Stage 1 · `Release` = needed for the first Play upload · `Later` = needed by a later stage (shown) · `Optional`.

---

## 0. One-time setup (not secrets, but needed first)

| Done | Item | Where |
|---|---|---|
| [ ] | Two Supabase projects: **staging** and **production** | supabase.com |
| [ ] | Two Firebase projects (or one project with two Android apps): **staging** and **production** | console.firebase.google.com |
| [ ] | A Google Cloud project for service accounts (Play, Play Integrity, OAuth) | console.cloud.google.com |
| [ ] | A deploy-only Supabase account (owns `SUPABASE_ACCESS_TOKEN`) | supabase.com |
| [ ] | Vercel team, a deploy-only Vercel account, and the web project(s) for **staging** and **production**; turn off automatic Git deploys for `main` (deploys run from GitHub Actions) | vercel.com |
| [ ] | GitHub Environments: `play-internal`, `play-production`, `db-staging`, `db-production`, `web-staging`, `web-production` | GitHub → Settings → Environments |
| [ ] | Required reviewer (the owner) on `play-production`, `db-production`, `web-production` | same |
| [ ] | Branch protection on `main` (required checks, 1 review, no force-push) | GitHub → Settings → Branches |
| [ ] | `pg_cron` and `pg_net` enabled; PITR or daily backups on production | Supabase → Database |
| [ ] | Play Integrity API enabled and linked to the app in Play Console | Play Console → App integrity |

Decisions still open:
- [ ] **Platform SMS sender** for staff OTP sign-in and phone invites (provider: ________). If no, remove the `PLATFORM_SMS_*` rows.
- [x] **Web hosting**: decided: **Next.js on Vercel** (spec §0.8 item 4, §0.12.5).
- [ ] **Crash reporting**: Crashlytics (no extra secret) or Sentry (`SENTRY_AUTH_TOKEN`).

---

## A. GitHub Actions secrets

GitHub → repository → Settings → Secrets and variables → Actions → *Environment secrets*.

### A.1 Android signing and Play

| Set | Name | Environment(s) | What it is | When | Owner | Next rotation |
|---|---|---|---|---|---|---|
| [ ] | `ANDROID_KEYSTORE_BASE64` | play-internal, play-production | Upload keystore (.jks), base64 (`base64 -w0 upload.jks`). Original .jks kept offline in two safe places | Release | | only if compromised (reset via Play Console) |
| [ ] | `ANDROID_KEYSTORE_PASSWORD` | play-internal, play-production | Keystore password | Release | | with the keystore |
| [ ] | `ANDROID_KEY_ALIAS` | play-internal, play-production | Key alias in the keystore | Release | | with the keystore |
| [ ] | `ANDROID_KEY_PASSWORD` | play-internal, play-production | Key password | Release | | with the keystore |
| [ ] | `PLAY_SERVICE_ACCOUNT_JSON` (internal) | play-internal | Service account with testing-track rights only | Release | | yearly |
| [ ] | `PLAY_SERVICE_ACCOUNT_JSON` (production) | play-production | Service account with production release rights | Release | | yearly |
| — | ~~`GOOGLE_SERVICES_JSON`~~ | — | Not used: the build reads the four Firebase values as variables (A.5), so no `google-services.json` is needed. Restrict the Firebase API key to the package + SHA-1 in Google Cloud. | — | | — |

### A.2 Database and functions deploy

| Set | Name | Environment(s) | What it is | When | Owner | Next rotation |
|---|---|---|---|---|---|---|
| [ ] | `SUPABASE_ACCESS_TOKEN` | db-staging, db-production | Personal access token of the deploy-only account | S1 | | every 6 months |
| [ ] | `SUPABASE_STAGING_DB_PASSWORD` | db-staging | Staging database password | S1 | | every 6 months |
| [ ] | `SUPABASE_PROD_DB_PASSWORD` | db-production | Production database password | before production | | every 6 months and after staff changes |
| [ ] | `STAGING_TEST_USERS` | db-staging, web-staging | JSON: emails + passwords of synthetic users of two test institutions (staging only) | S1 | | every 6 months |
| [ ] | `FCM_SERVICE_ACCOUNT_JSON` (staging) | db-staging | Firebase service account for FCM HTTP v1, copied into Supabase function secrets | S1 | | yearly |
| [ ] | `FCM_SERVICE_ACCOUNT_JSON` (production) | db-production | Same, production | before production | | yearly |

### A.3 Web deploy (Next.js on Vercel)

| Set | Name | Environment(s) | What it is | When | Owner | Next rotation |
|---|---|---|---|---|---|---|
| [ ] | `VERCEL_TOKEN` | web-staging, web-production | Vercel access token of the deploy-only account, scoped to the team | S1 (platform console) | | yearly |

Vercel project settings (set in Vercel → Project → Settings → Environment Variables, per environment, not in GitHub):

| Set | Name | Vercel environment | What it is |
|---|---|---|---|
| [ ] | `NEXT_PUBLIC_SUPABASE_URL`, `NEXT_PUBLIC_SUPABASE_ANON_KEY` | Preview/staging, Production | Public Supabase URL and anon key of that environment |
| [ ] | `NEXT_PUBLIC_CAPTCHA_SITE_KEY` | Preview/staging, Production | Public captcha site key |
| [ ] | server-only keys (only if a server route needs one) | same | Marked **Sensitive**; never `NEXT_PUBLIC_*`; never the Supabase service_role key unless a reviewed server route needs it |

### A.4 Optional

| Set | Name | Environment(s) | What it is | When | Owner | Next rotation |
|---|---|---|---|---|---|---|
| [ ] | `SENTRY_AUTH_TOKEN` | play-*, web-* | Only if Sentry is chosen over Crashlytics | Optional | | yearly |
| [ ] | `NOTIFY_WEBHOOK_URL` | all | Where workflow results are posted (Slack or similar) | Optional | | when changed |

### A.5 Variables (not secret, same screen → *Variables* tab)

| Set | Name | Environment(s) | What it is |
|---|---|---|---|
| [ ] | `ANDROID_UPLOAD_CERT_SHA256` | play-internal, play-production | Expected SHA-256 of the upload certificate (signature check) |
| [ ] | `SUPABASE_STAGING_REF` | db-staging | Staging project ref. **Add it as a secret**: `db-deploy.yml` reads `secrets.SUPABASE_STAGING_REF` |
| [ ] | `SUPABASE_PROD_REF` | db-production | Production project ref. **Add it as a secret**: `db-deploy.yml` reads `secrets.SUPABASE_PROD_REF` |
| [ ] | `VERCEL_ORG_ID`, `VERCEL_PROJECT_ID` | web-staging, web-production | Vercel team and project ids for the CLI deploy |
| [ ] | `NEXT_PUBLIC_SUPABASE_URL`, `NEXT_PUBLIC_SUPABASE_ANON_KEY` | web-staging, web-production | Same public values, used by the CI build and smoke tests (never the service_role key) |
| [ ] | `SUPABASE_URL`, `SUPABASE_ANON_KEY` | play-internal, play-production | Same values for the Android build config per flavour |
| [ ] | `FIREBASE_API_KEY`, `FIREBASE_APP_ID`, `FIREBASE_PROJECT_ID`, `FIREBASE_SENDER_ID` | play-internal, play-production | Firebase client values for push (from the app's `google-services.json`; not secret) |
| [ ] | `APP_LINK_HOST` | play-internal, play-production | Web domain whose `/join/` links open the app (optional) |
| [ ] | `CAPTCHA_SITE_KEY` | web-staging, web-production | Public captcha site key for the public forms |

---

## B. Supabase Edge Function secrets

Supabase Dashboard → Edge Functions → Secrets, or `supabase secrets set NAME=…`. **Set each one in the staging project and again in the production project** (different values).

`SUPABASE_SERVICE_ROLE_KEY` is provided by Supabase inside functions; nothing to set. It never goes into the app or the web client.

| Staging | Production | Name | What it is | When | Owner | Next rotation |
|---|---|---|---|---|---|---|
| [ ] | [ ] | `FCM_SERVICE_ACCOUNT_JSON` | Sending push via FCM HTTP v1 | S1 | | yearly |
| [ ] | [ ] | `PUSH_SEND_SECRET` | Random 32+ bytes. The database sends it when it wakes the `push-send` function (and, as header `x-ai-secret`, the `ai-worker` function, D204); the same value goes into Vault as `push_send_secret` (below) | S1 | | yearly (set both places together) |
| [ ] | [ ] | `OTP_CODE_PEPPER` | Random 32+ bytes; pepper for hashing OTP, 2FA and form-verification codes | S1 | | yearly (old codes expire within minutes) |
| [ ] | [ ] | `TENANT_SECRETS_KEK` | Key-encryption key for institution secrets in the database (skip if Supabase Vault is used) | S1 | | yearly, with re-encryption job |
| [ ] | [ ] | `PLATFORM_EMAIL_API_KEY` (or `PLATFORM_SMTP_HOST`, `PLATFORM_SMTP_PORT`, `PLATFORM_SMTP_USER`, `PLATFORM_SMTP_PASSWORD`) | Platform email sender. In use since D380 for the alerts to support staff (function `email-worker`; the key's shape tells Resend `re_`, SendGrid `SG.` or Postmark; SMTP only with SSL, port 465). Later also: invites, email 2FA codes, security alerts, export ready, deletion certificates | S1 | | yearly |
| [ ] | [ ] | `PLATFORM_EMAIL_FROM` | From-address for platform emails (not secret) | S1 | | — |
| [ ] | [ ] | `PLATFORM_SMS_*` (provider key, user, sender ID) | Platform SMS for staff OTP sign-in and phone invites (decision above) | S1 | | yearly |
| [ ] | [ ] | `PLAY_INTEGRITY_SERVICE_ACCOUNT_JSON` | Service account allowed to decode Play Integrity verdicts (spec 1.26 additions) | S1 | | yearly |
| [ ] | [ ] | `GOOGLE_OAUTH_CLIENT_ID`, `GOOGLE_OAUTH_CLIENT_SECRET` | Web OAuth client for the institutions' Google Drive (D371): Drive API on, scope `drive.file`, consent screen published to production (in testing the permission ends after 7 days), redirect address `<Supabase address>/functions/v1/drive/callback` | drive | | yearly |
| [ ] | [ ] | `CAPTCHA_SECRET` | Turnstile / hCaptcha secret for public forms | Later: Stage 6 | | yearly |
| [ ] | [ ] | `WEBHOOK_SIGNING_SECRET_PEPPER` | Random 32+ bytes; pepper for outgoing-webhook HMAC signatures | Later: Stage 8 | | yearly |
| [ ] | [ ] | `PLATFORM_BKASH_BASE_URL`, `PLATFORM_BKASH_APP_KEY`, `PLATFORM_BKASH_APP_SECRET`, `PLATFORM_BKASH_USERNAME`, `PLATFORM_BKASH_PASSWORD` | The platform's bKash tokenized-checkout merchant credentials for subscription billing (D221). Base URL: the sandbox `https://tokenized.sandbox.bka.sh/v1.2.0-beta` on staging, the live address bKash gives you on production. Until all five are set, the "Pay with bKash" button answers "not available yet". Also tick `bkash` under Console → Settings → Gateways | Later: Stage 8 | | per bKash rules (on staff change) |
| [ ] | [ ] | `PLATFORM_NAGAD_BASE_URL`, `PLATFORM_NAGAD_MERCHANT_ID`, `PLATFORM_NAGAD_PUBLIC_KEY`, `PLATFORM_NAGAD_PRIVATE_KEY` | The platform's Nagad merchant account for subscription billing (D322). Base URL: `https://sandbox-ssl.mynagad.com/api/dfs` for tests, `https://api.mynagad.com/api/dfs` live. The public key is Nagad's, the private key is the one you made for them; both as Nagad gives them (base64) or as PEM. Also tick `nagad` under Console → Settings | When Nagad opens the merchant account | | per Nagad rules (on staff change) |
| [ ] | [ ] | `PLATFORM_SSLCOMMERZ_BASE_URL`, `PLATFORM_SSLCOMMERZ_STORE_ID`, `PLATFORM_SSLCOMMERZ_STORE_PASSWORD` | The platform's SSLCommerz store for subscription billing (D323). Base URL: `https://sandbox.sslcommerz.com` for tests, `https://securepay.sslcommerz.com` live. Also tick `sslcommerz` under Console → Settings | When SSLCommerz opens the store | | yearly (on staff change) |
| [ ] | [ ] | `PLATFORM_AI_ANTHROPIC_KEY`, `PLATFORM_AI_GEMINI_KEY` | The platform's own AI keys, for institutions that turn on "Use the platform's AI" and pay with AI credit (D321). Only the `ai-worker` function reads them. After setting one, tick it under Console → Settings → Platform SMS and AI | When the platform sells AI credit | | yearly (on staff change) |
| [ ] | [ ] | Platform SMS key (not an environment secret) | Typed under Console → Settings → Platform SMS and AI with the send address and sender ID; kept in `private.platform_service`, never shown again (D321) | When the platform sells SMS credit | | per the SMS company |
| [ ] | [ ] | `PUBLIC_WEB_URL` | Not secret: the web address (e.g. `https://app.example.org`) that `billing-webhook` sends the payer back to after paying | Later: Stage 8 | | — |
| [ ] | [ ] | `PLATFORM_NAGAD_*`, `PLATFORM_SSLCOMMERZ_*` | Platform merchant credentials for Nagad and cards: no adapter yet (D221) | Later | | per gateway rules |
| [ ] | [ ] | `PLATFORM_ELEVENLABS_KEY` | ElevenLabs API key for the transcripts of voice notes (D370); platform-paid, counted per institution (Console → Plans → `voice_month`, 300 minutes a month when the plan does not say). Without it voice notes work, only without text. Restrict the key to Speech to Text. `PLATFORM_ELEVENLABS_ZERO_RETENTION=true` only on an ElevenLabs Enterprise account | media-worker | | every 6 months |
| [ ] | [ ] | `PLATFORM_GOOGLE_SHEETS_SA_JSON` | A Google service account (JSON key) with the Google Sheets API on; institutions share their sheets with its address (D326) | google-sheets | | yearly |
| [ ] | [ ] | `PLATFORM_META_APP_ID`, `PLATFORM_META_APP_SECRET`, `PLATFORM_META_VERIFY_TOKEN` | The platform's Meta app for Facebook Lead Ads (OAuth + leadgen webhook, D325); the verify token is a word we make up and type at Meta. `PLATFORM_META_GRAPH_VERSION` is optional | facebook-leads | | yearly |
| [ ] | [ ] | `PLATFORM_AI_ANTHROPIC_KEY`, `PLATFORM_AI_GEMINI_KEY` | Only if the platform offers metered AI | Optional: Stage 7 | | every 6 months |
| [ ] | [ ] | `IP_GEO_API_KEY` | Only if approximate login place lookup is turned on (1.26.5) | Optional | | yearly |

### B.1 Supabase Vault (database secrets)

Supabase Dashboard → Database → Vault → *Add new secret*, in each project. The minute cron reads them to wake `push-send`; without them notices still reach the inbox but no push is sent.

| Staging | Production | Name | What it is | When | Owner | Next rotation |
|---|---|---|---|---|---|---|
| [ ] | [ ] | `project_url` | The project URL, e.g. `https://<ref>.supabase.co` (not secret, kept with the other) | S1 | | — |
| [ ] | [ ] | `push_send_secret` | The same value as the function secret `PUSH_SEND_SECRET` | S1 | | with `PUSH_SEND_SECRET` |

---

## C. Institution secrets (for reference: nothing to set here)

Each institution's admin enters these in the app (Settings → Providers). They are encrypted in the database with `TENANT_SECRETS_KEK` / Vault, write-only in the UI (`••••1234`), read only inside SECURITY DEFINER functions, and never stored in GitHub.

SMS gateway · Facebook Page token (Lead Ads, from consent) · WhatsApp Business Cloud API · email (SMTP or API) · payment gateways (bKash / Nagad / SSLCommerz / card) · own AI keys · iLovePDF and remove.bg accounts · Google Drive and Calendar refresh tokens (from consent) · call-tracking / telephony provider · outgoing-webhook signing secrets (generated) · incoming API keys (hashed) · SMS inbound token (generated).

---

## D. Not secrets (often mistaken for them)

Supabase project URL and **anon** key (safe only because RLS is correct) · upload certificate SHA-1 / SHA-256 · Play app-signing key SHA-1 (add it to the OAuth clients and Firebase) · package name · project refs · bucket names · captcha site key.

---

## Incident log

| Date | Secret | What happened | Actions taken (revoke → update → redeploy → audit) | By |
|---|---|---|---|---|
| | | | | |
