"""Self-tests for the CI scripts: run with `python3 -m unittest discover scripts/ci/tests`."""
import sys
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))

import i18n_check  # noqa: E402
import sql_lint  # noqa: E402


class SqlLintTest(unittest.TestCase):
    def test_every_rule_fires_on_bad_sql(self):
        sql_lint.tenant_tables_global.clear()
        codes = {e.split()[0] for e in sql_lint.lint_file(HERE / "bad_migration.sql")}
        self.assertEqual(codes, {"T1", "T2", "F1", "G1", "I1", "I2", "P1"})

    def test_placeholder_pattern(self):
        self.assertEqual(i18n_check.PLACEHOLDER.findall("%1$d of {name}"), ["%1$d", "{name}"])



class ConfigPacksTest(unittest.TestCase):
    def test_boundary_violations_are_reported(self):
        import json
        import config_packs_check as c
        from jsonschema import Draft202012Validator

        v = Draft202012Validator(json.loads(c.SCHEMA.read_text(encoding="utf-8")))
        errs = c.check(HERE / "packs" / "coaching.json", v)
        self.assertEqual(len(errs), 2, errs)
        self.assertTrue(all("out of scope" in e for e in errs))


class ScreenHeaderTest(unittest.TestCase):
    def test_screens_without_a_header_are_reported(self):
        import tempfile
        import screen_header_check as h

        with tempfile.TemporaryDirectory() as tmp:
            src = Path(tmp) / "android" / "app" / "src" / "main"
            src.mkdir(parents=True)
            (src / "A.kt").write_text(
                "@Composable\nfun GoodScreen() {\n    AtScreen(\"Hi\") { Body() }\n}\n\n"
                "@Composable\nprivate fun Frame(content: @Composable () -> Unit) {\n    AtTopBar(\"x\")\n}\n\n"
                "@Composable\nfun ViaFrameScreen() {\n    Frame { }\n}\n\n"
                "@Composable\nfun BareScreen() {\n    Column { Text(\"no header\") }\n}\n",
                encoding="utf-8",
            )
            problems = h.scan(Path(tmp))
        self.assertEqual(len(problems), 1, problems)
        self.assertIn("BareScreen", problems[0])


if __name__ == "__main__":
    unittest.main()
