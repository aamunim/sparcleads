# Backlog — skipped and remaining work

Audit date: 2026-12-07. "Server only" = the database RPCs exist and are tested, but no app or console screen calls them.

## 1. Server built, no screen (app / console)
- Institution type & preset: type picker at creation, multi-level setup, pack preview/apply (`onboarding_*`, `apply_pack`), Settings → type & levels.
- Missing config packs: kg, school, college, polytechnic (only coaching and university exist).
- Custom field builder, form builder (`get_form`), terminology editor (`get_terms`), module on/off (`get_modules`).
- Data export (`export_start`), saved filters (`saved_filter_save`), unmerge (`unmerge_lead`), bulk mark lost (`bulk_mark_lost`).
- Consent / opt-out page, block list.
- Help, tours, practice mode, what's new (`whats_new_for`).
- Login sessions & devices, 2FA recovery codes, staff security.
- Change invitation role, request/cancel closing, "not me" report, team report view (`reports_team_view`), money compare (`compare_money`).
- Lead year, admission placement, student ID rule (`set_lead_year`, `set_admission_placement`, `student_id_rule_save`).
- Next-call counts, active call locks, lead score recalc, muted notifications, save phone call, inbound link, my institutions switcher.
- Platform console: config editor (`platform_set_config`), restore institution, gateway events, help editor, manual payment settle.

## 2. Spec features not built
- Builders: pipeline, list views, automation rules, scoring rules, SLA (spec 2.30–2.35).
- Voice notes with transcription (2.44), Google Drive files (2.45), phone contact groups (2.47).
- Full offline field work (2.56), Google Calendar sync (2.57), call-tracking numbers (2.58).
- Alumni (6.1–6.2).
- Web console for institutions (9.1).

## 3. Earlier backlog
- Billing: spend SMS/AI from wallets via `private.credit_use`; Nagad and SSLCommerz; gateway refunds; tokenised auto-renewal; bKash IPN; email staff on new support message; support voice notes and three-finger screenshot in the app.
- Lead sources: Facebook Lead Ads, Google Sheets.
- Console: Bangla/English switch, "credits low" attention item, links from dead webhooks / failed SMS to the institution.
- Messaging: rest of email channel, SMS Center filters and delivery reports, AI SMS writing.
- Reports: Report Builder charts, export, scheduled delivery.
- Other: rest of self-service, referral extras, rest of event mode, more AI extras.

## 4. Owner tasks (not code)
- Build and publish the APK on Play.
- Set up email and SMS senders.
- Set the bKash secrets (`PLATFORM_BKASH_*`) and turn bKash on.
- Set plan prices and included credits.
- After each migration PR: run db-deploy with backup ticked.
