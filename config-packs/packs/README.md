# Official configuration packs

One JSON file per pack, named `<pack_id>.json` (`kg`, `school`, `college`, `polytechnic`,
`university`, `coaching`), validated by `scripts/ci/config_packs_check.py` against
`../schema/pack.schema.json`. The first packs (Coaching, University: wave 1, §0.13.9) arrive
with the onboarding wizard; the dry-run apply on the test database arrives with `apply_pack`.
