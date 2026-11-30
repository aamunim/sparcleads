# Decisions log

Decisions that settle open points ("decide") in the spec. The spec's own binding list is "Decisions taken during the completeness review"; this file records what was decided later, when, and why. Newest last.

| # | Date | Decision | Spec reference |
|---|---|---|---|
| D1 | 2026-11-29 | Default roles and keys: `owner`, `admin`, `manager`, `team_leader`, `counsellor`, `accounts`, `viewer`. Owner, Admin, Team Leader and Counsellor are system roles (cannot be deleted). | Decisions 3; §0.6 additions; F.14 |
| D2 | 2026-11-29 | Public URLs: `https://<platform-domain>/i/<institution-slug>/<page>`; invite links `https://<platform-domain>/join/<token>`. | Decisions 6; §0.8 additions |
| D3 | 2026-11-29 | The won stage is "Admitted"; "Admission confirmed" is the final state reached when every confirmation step is done (`confirmed_at`). | Decisions 1; F.16 |
| D4 | 2026-11-29 | Local data on the phone (Room) is encrypted with SQLCipher; the session lives in Keystore-backed storage; both excluded from Android backup. | §0.4 additions |
| D5 | 2026-11-29 | Crash and performance reporting: Firebase Crashlytics and Performance Monitoring. `crash_reports` is still kept for the platform inbox. | §0.4 additions; §1.33.6 |
| D6 | 2026-11-29 | Branches: the data model (`branches`, `branch_id` columns) is built in Stage 1; branch screens come with the Branches module. | §0.3 additions item 3; §1.14 additions |
| D7 | 2026-11-29 | Platform SMS (staff sign-in codes and phone invites) goes through a provider adapter; the provider is chosen later. | §0.12.10 B additions |
| D8 | 2026-11-29 | Work happens on short branches; each Stage 1 step (1-A … 1-I) is reviewed in a pull request before it reaches `main`. | §0.12.1 |
| D9 | 2026-11-29 | Web stack: one Next.js app (App Router, TypeScript) on Vercel for the platform console, the public pages and the later institution web console. | §0.8 item 4; §0.12.5 |
| D10 | 2026-11-30 | Voice-note transcription: ElevenLabs through the platform's key, metered per institution. | §0.4; 2.44 additions |
| D11 | 2026-11-30 | Referral rewards: when and how much is set by each institution in Settings. | 6.3 additions |
| D12 | 2026-11-30 | The Android Dashboard screen is merged into Reports → Overview. | 4.2 additions |
| D13 | 2026-11-30 | Android application id `com.sparcleads.admissiontracker` (can change only before the first Play upload). Kotlin package root `com.sparcleads.atracker`. | §0.12.1 |
| D14 | 2026-11-30 | The `shared` Kotlin Multiplatform module starts with a JVM target only (used by Android and by server-side tests); Android, iOS and JS targets are added when a client needs them. | §0.4 |
| D15 | 2026-11-30 | UI strings have one source, `i18n/en.json` and `i18n/bn.json`; Android resources are generated from them (`scripts/i18n/gen_android_strings.py`) and CI fails when the generated files are stale or a key lacks Bangla text. | §0.12.1 additions; §1.31 |
