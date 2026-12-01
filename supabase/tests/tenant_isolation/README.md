# Tenant-isolation tests

One file per tenant table (every table with `institution_id`), **generated** by
`scripts/ci/gen_db_tests.py` from the migrations and `fixtures.json` (§0.12.1 review additions).
Each file proves that the Owner of institution 1, working in institution 1, cannot select,
update, remove or insert rows of institution 2, and (where the role may read the table) can read
its own rows.

When you add a tenant table, add its fixture row to `fixtures.json` and run:

```bash
python3 scripts/ci/gen_db_tests.py
```

CI (`db-check`) fails when a tenant table has no fixture or a generated file is stale.
