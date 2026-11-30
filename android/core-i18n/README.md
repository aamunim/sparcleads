# core-i18n

`src/main/res/values*/strings.xml` are **generated** from `/i18n/en.json` and `/i18n/bn.json`
by `scripts/i18n/gen_android_strings.py`. Do not edit them by hand; CI fails when they are stale
(decisions D15).
