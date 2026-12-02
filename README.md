# Admission Tracker

Multi-tenant SaaS that turns new leads into admissions for Bangladeshi institutions
(kindergarten to university, coaching). Native Android app, Supabase backend, Next.js web on Vercel.

- Specification: [`docs/spec/Admission-Tracker-SPEC.md`](docs/spec/Admission-Tracker-SPEC.md) (read §0, Product boundary, Decisions and Corrections first)
- Decisions taken since: [`docs/decisions.md`](docs/decisions.md)
- Secrets (names and places only, never values): [`docs/secrets-register.md`](docs/secrets-register.md)
- Going live for the first time (step by step, Bangla): [`docs/go-live.md`](docs/go-live.md)
- Screen mockups: [`docs/mockups/`](docs/mockups/)

## Layout (§0.12.1)

| Folder | What | Check locally |
|---|---|---|
| `android/` | Kotlin + Compose app (`app`, `core-*`, later `feature-*`) | `cd android && ./gradlew lintDebug testDebugUnitTest assembleDebug` (needs the Android SDK) |
| `shared/` | Kotlin Multiplatform rules (phone, IDs, formulas), JVM target for now | `cd shared && ./gradlew jvmTest` |
| `supabase/` | migrations, one rollback per migration, pgTAP tests, Edge Functions, synthetic seed | `supabase db start && supabase test db` |
| `platform-web/` | Next.js platform console and public pages (`/i/<slug>/…`) | `cd platform-web && npm ci && npm run lint && npm run typecheck && npm test && npm run build` |
| `config-packs/` | official configuration packs and their JSON schema | `python3 scripts/ci/config_packs_check.py` |
| `i18n/` | the single source of UI strings (English, Bangla) | `python3 scripts/ci/i18n_check.py` |
| `scripts/` | CI checks and the string generator | `python3 -m unittest discover scripts/ci/tests` |

After editing `i18n/*.json`, regenerate the Android strings:

```bash
python3 scripts/i18n/gen_android_strings.py
```

## Platform console (`/console`)

Platform staff sign in with email and password, then two-step sign-in with an authenticator app
(required, §8.4.1). The first staff member is added once, in the Supabase SQL editor of each
environment, after they have created an account:

```sql
insert into public.platform_admins (user_id, role, full_name)
select id, 'owner', 'Your name' from auth.users where email = 'you@example.com';
```

Roles: `owner` (everything), `billing`, `support`, `engineer`, `read_only` (§8.4.10).

## Workflows (§0.12)

- `ci.yml`: every pull request and push to `main`; jobs run by path. `ci-ok` is the required check.
- `android-release.yml`, `db-deploy.yml`, `platform-web-deploy.yml`: skip themselves until their secrets exist in the matching GitHub Environment.

## Rules that CI enforces

- Every tenant table has `institution_id`, row level security and a tenant-isolation test.
- A migration already on `main` is never edited; each migration has a rollback file or says `-- irreversible: <reason>`.
- Every string key has Bangla text with the same placeholders.
- No keys, keystores, `.env` or `google-services.json` in the repository.
