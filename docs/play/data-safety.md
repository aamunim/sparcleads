# Google Play: privacy policy and Data safety answers (D304)

Fill the Play Console forms from this file. It describes the app as built on 24 December 2026; change it, and `/privacy`, when the app starts or stops collecting something.

## Before you start

1. On the web deployment set `NEXT_PUBLIC_PUBLISHER_NAME` (the developer name shown on Play) and `NEXT_PUBLIC_PRIVACY_EMAIL` (an address you read). `/privacy` shows both.
2. Deploy `platform-web` and run db-deploy.
3. Privacy policy URL: `https://<web domain>/privacy`.

## Data safety: overview

| Question | Answer |
|---|---|
| Does your app collect or share any of the required user data types? | Yes |
| Is all of the user data collected by your app encrypted in transit? | Yes |
| Which methods of account creation does your app support? | Username and password (accounts are made through an institution's invite) |
| Delete account URL | `https://<web domain>/delete-account` |
| Do you provide a way for users to request that some or all data is deleted without deleting the account? | No |
| Independent security review | No |

## Data types

**Shared: No for every type.** Hosting, Firebase, SMS/email, payment and AI companies process data for us or for the institution (service providers), which Play does not count as sharing. WhatsApp and export files are sent by the user's own action.

All are **Collected**, **not processed ephemerally** (except where said).

| Category → type | What it is in the app | Required or optional | Purposes |
|---|---|---|---|
| Personal info → Name | Staff name; applicant and guardian names | Required | App functionality, Account management |
| Personal info → Email address | Staff sign-in email; applicant email | Required | App functionality, Account management |
| Personal info → Phone number | Staff and applicant numbers | Required | App functionality, Account management |
| Personal info → User IDs | Account id, student id | Required | App functionality, Account management |
| Personal info → Address | Applicant area and address fields | Optional | App functionality |
| Personal info → Other info | Guardian, studies and the institution's own fields (e.g. date of birth) | Optional | App functionality |
| Financial info → Other financial info | Admission fees and payments recorded; deposit details for the institution's bill | Optional | App functionality |
| Messages → Other in-app messages | Support chat | Optional | App functionality |
| Messages → Emails | Emails written in the app to applicants, kept with the lead | Optional | App functionality |
| Messages → SMS or MMS | SMS written in the app to applicants, sent by the institution's SMS company and kept with the lead. The app does not read the phone's SMS | Optional | App functionality |
| Files and docs → Files and docs | Files picked for an email (PDF, picture, Word, Excel); PDF and audio files added to a lead, kept in the institution's own Google Drive | Optional | App functionality |
| Photos and videos → Photos | Profile photo, support screenshots, institution logo, photos of papers added to a lead | Optional | App functionality, Account management |
| Audio → Voice or sound recordings | Voice notes that staff record on a lead; with transcripts on, ElevenLabs turns them into text | Optional | App functionality |
| Contacts → Contacts | Call history (call log sync, coded numbers) and phonebook or call log numbers when adding leads | Optional | App functionality |
| App activity → App interactions | How long the app was open (shown to the institution) | Required | App functionality, Analytics |
| App activity → Other user-generated content | Notes, call results, visits | Required | App functionality |
| App info and performance → Crash logs | The app's own crash reports | Required | App functionality, Analytics |
| App info and performance → Diagnostics | Notification check, speed check, call sync health | Required | App functionality, Analytics |
| Device or other IDs → Device or other IDs | Notification token and a per-install key for the sessions list | Required | App functionality |

**Not collected:** location, health, music files, calendar, web browsing, the SMS on the phone, installed apps.

**Changed on 24 December 2026:** Audio → Voice or sound recordings was added (voice notes, D369), and Photos and Files and docs now include files on a lead (D372). Send this form, and have the new `/privacy` live, before the first `.aab` with the microphone is uploaded.

**Changed on 23 December 2026:** Emails, SMS and Files and docs were added (email to applicants with files came with D314). Change these three in the Play Console if the form was sent before.

The applicant's web pages, online payment, Facebook leads and Google Sheets are not part of the app, so they are in the privacy policy and not in this form.

## Other App content declarations

| Item | Answer |
|---|---|
| Ads | No, the app has no ads |
| App access | All functionality needs sign-in: give a demo account (an institution with sample leads; no two-step sign-in) |
| Target audience | 18 and over |
| News / health / government / financial features | None of these (fees are recorded for a school, the app gives no financial service) |
| Content rating | Utility / productivity; no user content shown to the public |

## Permissions

| Permission | Why | What to declare |
|---|---|---|
| `READ_CALL_LOG` | Call log sync and picking callers as leads | Call log declaration: see `README.md` |
| `CALL_PHONE` | The Call button | Nothing extra |
| `READ_CONTACTS` | Picking people from the phonebook as leads | Nothing extra |
| `POST_NOTIFICATIONS` | Notifications | Nothing extra |
| `RECORD_AUDIO` | Recording a voice note, only while the app is on the screen | Nothing extra; the Data safety line for Audio |
