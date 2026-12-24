# Backlog — skipped and remaining work

Audit date: 2026-12-07. "Server only" = the database RPCs exist and are tested, but no app or console screen calls them.

## 0. Paused list (2026-12-21) — do these later
The owner paused this list to correct the existing screens first. Pick up from here afterwards.

**Lead page corrections in progress (2026-12-21)**
- [x] A (items 1, 2, 6): direct call, result sheet after the call, coming back keeps the page (D276).
- [x] B (item 3): last note or call with its date on the lead card; tap opens a peek sheet (D277).
- [x] C (item 4): tidier sort and filter sheets, quick chips, a "keep in place" pin (D278).
- [x] D (item 5): long press opens an action sheet (list and pipeline board), bulk mode from there (D279).

**Lead screens redesign (2026-12-21, mockup: four phone screens)**
- [x] E: call from the list without opening the lead page; result sheet over the list (D281).
- [x] F: lead list and card redesign (today counters, call button on the card, due chip) (D282).
- [x] G: lead page redesign (header with stage progress, next-task card, tabs, bottom call bar) (D283).
- [x] H: pipeline board redesign (stage bar and tabs, column late/today counts, compact cards with call) (D284).
- [x] "Days in this stage" on board cards and a stuck count per column; drag a card onto a stage tab to move it (D297).

**Server built, no screen (left from the server-only run, parts 7–8)**
- Part 7, platform console:
  - [x] Restore an institution and the gateway log (D285).
  - [x] Config editor: covered by Settings (D216); only the Android package name stays SQL-only. Manual settle: Confirm payment already does it; `billing_payment_settle` is for the gateway callback only (D285).
  - [x] Help editor and its feedback (D292).
- [x] Part 8, public web: the opt-out page behind the STOP link (D294).

**Spec features not built**
- Pipeline and list view builders (2.30–2.35). Done: stage requirements and per-stage stale days (D303), course pipelines and moving leads off a stage (D305), saved views (D306), lead card designer (D307). List grouping and the board course picker (D308), views and card design for the Students list (D309).
- Voice notes (2.44): done in D369, D370, D374 (website) and D377. Google Drive files (2.45): done in D371, D372, D374 (website) and D375; paper upload rules in D378. Phone contact groups (2.47): done in D337.
- Web console for institutions (9.1): sign-in and dashboard done in D338, leads table in D339, changes to leads in D340, students table in D341, reports in D342, adding and editing a lead in D343, renamed words and light or dark in D344, papers in D345, payments and receipts in D346, leads as a CSV file in D347, admission in D348, fee talk and discounts in D349, own fields on the lead panel in D350, report builder in D351, comparing people in D352, more filters and columns for the leads table in D379 (still open: filtering by an own field).
- [x] The signed-out account deletion page and the console screen for its requests (D300).
- [x] Profile photo and email change (D301). Colleagues' photos in lists and an admin changing a member's email (D310).
- [x] Opted-out CSV export and the Play update card (D298).
- [x] Speed check by role or member (D302).

**Extras left for later**
- Billing: charging the renewal automatically (needs a contract with bKash or SSLCommerz, D324), Nagad refunds through the gateway (needs Nagad's own refund document, D335).
- Lead sources: Facebook Lead Ads (D325) and Google Sheets (D326, D336) are done; both wait for the platform's keys.
- Messaging: email done in D314, D315 and D331; AI drafts and SMS sign-in in D313, the AI picking whom to SMS in D332.
- Reports: Report Builder charts and export done in D195–D196, scheduled delivery in D197 and D311 (monthly, email), Excel and PDF with the email in D330. Still open: WhatsApp to staff.
- Self-service page: downloads, QR and "Continue your application" (form and papers: D316; test and offer: D317; payment: D318, needs the institution's bKash merchant account).
- Event mode: done (after-fair follow-up, Home card and morning notice in D334, speed-to-lead after the event in D358).
- Technical: Hilt, AGP 9 / Gradle 9 (wait until closed testing ends).

**Blocked (needs an outside service or the owner's choice)**
- WhatsApp Cloud API (and WhatsApp sends from rules), Google Calendar sync, hotline and call-tracking numbers, captcha (pick a service), full offline work and sync.

**Owner tasks**
- Publish the APK on Play; set up email and SMS senders; bKash secrets; plan prices and credits.

## 1. Server built, no screen (app / console)
- Institution structure (branch → department → class → section): server done in D287, Settings → Structure screens in D288; add lead, lead filters and member area in D289; admission by branch and the branch pick on the public apply page in D290; the type step when creating an institution (with the matching structure) in D291; branch and department in the form layouts and the department pick at admission in D293. seat limit per section in D295; department in the Report Builder in D296.
- Institution type & preset: done in D225 (Settings → Type & levels, Home card, four new packs, stages added by packs). Key fields, templates and draft rules inside packs: done in D286. The type step when creating an institution: done in D291. Still open: checking each pack against two real institutions (§0.13.9).
- Form builder (`get_form`). Custom field builder for leads: done in D229 (other records: D258; file, photo and formula kinds: D383; signature and link kinds still open). Terminology editor and module on/off: done in D228.
- Data export (`export_start`): done in D244 (Settings → Institution → Data & closing). Unmerge (`unmerge_lead`) done in D271; bulk mark lost was dropped from the server.
- Consent card and the apply form's agreement text done in D275; the public opt-out page in D294. Block list: done in D229.
- Help, tours, practice mode: done in D245 (tour anchors not highlighted; practice records beyond sample leads later); practice progress in Members and reset for everyone in D275. What's new: done in D227.
- 2FA recovery codes and staff security (D270), login sessions & devices (D226/D227): done.
- Change invitation role (D270), request/cancel closing (D244) and the "not me" report are done. (`reports_team_view` and `compare_money` are permission checks the app already makes; no screen needed.)
- ~~Lead year, admission placement~~ done in D273; student ID rules done in D272.
- ~~Next-call counts, active call locks, muted notifications~~ done in D274 (save phone call, my institutions, score recalc and inbound link need no new screen).
- Platform console: config editor (`platform_set_config`), restore institution, gateway events, manual payment settle.

## 2. Spec features not built
- Builders: pipeline and list views (spec 2.30–2.35). Automation rules, scoring rules and SLA are done (D231, D232).
- Voice notes (2.44): done in D369, D370, D374 (website) and D377. Google Drive files (2.45): done in D371, D372, D374 (website) and D375; paper upload rules in D378. Phone contact groups (2.47): done in D337.
- Full offline field work (2.56), Google Calendar sync (2.57), call-tracking numbers (2.58).
- ~~Alumni (6.1–6.2)~~: the referrer part is built; the rest is out of scope by the product boundary (D337).
- Web console for institutions (9.1): sign-in and dashboard done in D338, leads table in D339, changes to leads in D340, students table in D341, reports in D342, adding and editing a lead in D343, renamed words and light or dark in D344, papers in D345, payments and receipts in D346, leads as a CSV file in D347, admission in D348, fee talk and discounts in D349, own fields on the lead panel in D350, report builder in D351, comparing people in D352, more filters and columns for the leads table in D379 (still open: filtering by an own field).

## 3. Earlier backlog
- Billing: SMS and AI from wallets done in D321, delivery reports for the platform's SMS in D331; email to support staff done in D380, voice notes and the three-finger picture in the support chat in D381.
- Lead sources: Facebook Lead Ads (D325) and Google Sheets (D326, D336) are done; both wait for the platform's keys.
- [x] Console: database errors in Bangla, institutions low on credit, whose webhooks and SMS failed (D329).
- Messaging: email done in D314 and D315; SMS Center filters and delivery reports done in D312, AI drafts in D313.
- Reports: Report Builder charts and export done in D195–D196, scheduled delivery in D197 and D311 (monthly, email), Excel and PDF with the email in D330. Still open: WhatsApp to staff.
- Other: rest of self-service, referral extras, rest of event mode, more AI extras.

## 4. Owner tasks (not code)
- Build and publish the APK on Play.
- Set up email and SMS senders.
- Set the bKash secrets (`PLATFORM_BKASH_*`) and turn bKash on.
- Set plan prices and included credits.
- After each migration PR: run db-deploy with backup ticked.

## 5. Found in the second audit (2026-12-07)

### Settings tiles the spec asks for that the app does not have (§2.28)
- Institution: profile, branches, branding, terminology, modules and security policy done in D228. Data export & closing done in D244, help & tours in D245, the app using renamed words in D246, the rest of the security policy in D247, fingerprint unlock for the app lock in D263.
- Forms & fields: custom lead fields and blocked numbers & words done in D229; form layouts (Add / Edit lead, online admission form) and public form protection and texts done in D230. Conditional fields (`show_if`) and sections of own fields done in D255 (by the course in the lead forms: D361; source, branch, admission course and payment method: D384; several conditions: D388). Phone codes on public forms done in D256. Admission / Guardian / Payment forms (built-in fields) done in D257, and their own fields (student, guardian, payment) in D258, their sections and conditions in D259; own fields in the lead CSV export in D260. The payments export with own payment fields in D261. Own choice and yes/no fields as Report Builder groupings in D262; filters by them and many-choice fields in D269. Still open: captcha (the test-mark form has no optional fields, so it needs no settings).
- Rules: scoring and Reminders & SLA done in D231, automation rules in D232 (fee plans and payment methods were already in Settings → Fees). Rule Wait / Branch steps and AND/OR conditions done in D266. Staff SMS alerts done in D267. Still open: WhatsApp rule sends (needs a server-side WhatsApp send). Per-person quiet hours done in D265.
- Communication: section with SMS, Email and Messaging rules (consent, stop words, sending hours, limits, STOP link) done in D233. The batch total counting the STOP link done in D268. Still open: calendar sync, hotline & tracking numbers, WhatsApp / email provider pages.
- Leads: pipeline board and campus visit settings done in D234; lead cards and lead filters settings done in D235. Campaigns list done in D240. Applicant feedback (visit → SMS → public page, settings with 30-day summary) done in D241; its Reports page done in D243; after an admission test and by email done in D363; WhatsApp later. WhatsApp opens (return sheet, lead page card, card line, Activity filter row) done in D242; its Home and person cards and report section in D386 , Excel and the website's Reports in D387. Still open: offline & sync.
- Team: double-call warning, call lock and notification settings done in D248 (quiet hours stay in Reminders & SLA). Roles editor done in D249, web access setting in D250 (the institution website itself is still a later add-on).
- Students tab settings and phone contacts access done in D264.

### More tab rows missing (§1.20)
- Profile page, change password, delete my account, privacy policy: done in D226. The signed-out deletion request and its console screen done in D300. Profile photo and email change done in D301.
- Push health, notification check, speed check, list design (New / Classic), what's new, opted out list, form inbox: done in D227. Opted-out CSV export and the Play update card done in D298. Speed check by role or member done in D302.
- Security (2FA with an authenticator, devices, "not me") and the switcher on the profile card are done in D226; app lock and email/SMS second factors in D247.

### Left "for later" in decisions
- D23/D24: Hilt and the AGP 9 / Gradle 9 upgrade (libraries held below their latest versions).
- D95: voice notes in hand over done in D377; branch rule in lead visibility in D385.
- D120: done (grouped "N leads" lines in D356, the merge-undo button in D271).
- D131: per-level academic years: done in D328.
- D167: done (AI shares in D206, the Excel file in D357).
- D183: done (delivery reports in D312, sign-in by SMS in D313).
- D190 (email): platform sender (for support alerts) and the daily SPF/DKIM check done in D380 (on request: D367). Opened/clicked done in D331. SMTP, files and bulk email done in D314, bounces and one-click unsubscribe in D315.
- D202 (self-service): done (sending the link by an automation rule in D355; the page in English in D353; downloads, QR and "Continue your application" done in D333; offer letter and conditions in D365).
- App lock (1.26) is built in D247, fingerprint unlock in D263. The upload pipeline (2.48) was dropped in D254.
