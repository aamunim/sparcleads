# Tenant-isolation tests

One file per tenant table, generated from the schema (§0.12.1 review additions). Each file
proves that a member of institution 1 cannot select, insert, update or delete rows of
institution 2. The generator and the first files arrive with the DB foundation (step 1-B);
CI then fails when a table with `institution_id` has no file here.
