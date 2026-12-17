# Migration A revision 4 — hosted rollback rehearsal report

Date: 17 December 2026. Script: `docs/careers/migration-a-hosted-rehearsal.sql` (1,448 lines; migration, fixtures and tests in one transaction ending in `ROLLBACK`). Run once by Elias Baumann in the Supabase SQL Editor. Post-check: `docs/careers/hosted-rehearsal-postcheck.sql`, run unchanged and read-only afterwards.

Nothing permanent was executed. The permanent migration remains unauthorized.

## 1. Rehearsal result (as reported by Elias from the SQL Editor)

| Item | Result |
| --- | --- |
| Test groups | 58 |
| Fully passed | 54 |
| Partially passed | 3 (06, 20, 30) |
| Not executed | 1 (39) |
| Failed | 0 |
| Existing Careers regression tests | 12 of 12 passed |
| Additional hosted environment checks | 4 of 4 passed |
| Existing-object fingerprints before, at the start of and after the rehearsal | Identical |
| Ending | Intended `P0001 REHEARSAL_RESULT` exception |

The raw result text is not stored in the project; this section records the summary Elias reported. The verification below was performed independently of it.

## 2. Rollback verification (read-only, after the run)

| Check | Result |
| --- | --- |
| Tables in schema `public` | Exactly the 5 existing Careers tables; none of the 15 proposed |
| Functions in schema `public` | Exactly the 6 existing; none of the 13 proposed |
| Views, sequences, custom types in `public` | None |
| Role `sync_careers_app_audit_writer` | Absent |
| Careers roles | The same 3, all no-login, not superuser, no row-security bypass, no inherit |
| Open or prepared transactions, leftover exclusive locks | 0 |
| Record counts | 1 vacancy, 1 client, 2 history events, 0 public positions, 1 administrator role (as before) |
| Storage buckets | 0 |
| Extensions | Unchanged (`pg_cron`, `pg_net` still not installed) |
| Public vacancy feed with the public key | HTTP 200, empty list (no vacancy is published) |
| The 5 existing tables with the public key | Refused (401) |
| Proposed tables with the public key | Not found (404) |

## 3. Temporary Auth accounts

Four accounts existed for the rehearsal (`rehearsal-admin`, `-editor`, `-outsider`, `-leaver`, all `@example.invalid`, sign-in blocked, never signed in, no sessions). Each was confirmed by its test address and then deleted through the Auth administration interface; all four deletions returned success. Afterwards: 1 account in total, 0 identities, sessions or refresh tokens belonging to anyone other than the administrator.

## 4. Post-check results (every column)

| Column | Expected | Returned |
| --- | --- | --- |
| proposed_tables_count | 0 | 0 |
| proposed_functions_count | 0 | 0 |
| temporary_role_count | 0 | 0 |
| only_the_5_existing_tables | true | true |
| only_the_6_existing_functions | true | true |
| policies_unchanged | true | true |
| triggers_unchanged | true | true |
| indexes_unchanged | true | true |
| role_memberships_unchanged | true | true |
| careers_roles_unchanged | true | **false — defect in the check, not in the database (see below)** |
| schema_permissions_unchanged | true | true |
| existing_objects_and_permissions_unchanged | true | true |
| existing_records_unchanged | true | true |
| fictional_records_count | 0 | 0 |
| temporary_accounts_count | 0 | 0 |
| only_the_administrator_account_exists | true | true |
| administrator_account_unchanged | true | true |
| only_the_administrator_role_exists | true | true |

Unexpected value: `careers_roles_unchanged` returned false. Cause: the check lists the role names with `ORDER BY 1`, which inside this kind of list sorts by the constant 1, not by name, so the database returned the three names in an arbitrary order (`role_reader, public_reader, audit_writer`) and the text comparison failed. A follow-up read-only query sorting by name returned exactly `sync_careers_audit_writer,sync_careers_public_reader,sync_careers_role_reader`, 3 roles, attributes as before. The roles are also covered, with their attributes and memberships, by `existing_objects_and_permissions_unchanged`, which returned true. The approved script was not altered; the corrected ordering (`ORDER BY rolname`) should be used in the post-execution check of the permanent migration.

## 5. Unchanged existing state

- Administrator account: same identity, address, confirmation, password fingerprint, not blocked, not deleted; still the only account and the only role (Admin, active). Its last sign-in predates the rehearsal.
- Existing Careers records: fingerprint identical to the pre-rehearsal snapshot.
- Existing functions, table definitions, columns, permissions, policies, triggers, constraints, indexes, roles, memberships and default privileges: fingerprint identical to the pre-rehearsal snapshot (`62c6c2108d945d142d3ca750588afc94`).

## 6. Outstanding limitations

Tests 06, 20 and 30 (partial) and 39 (not executed) are recorded in `docs/careers/applications-acceptance-requirements.md`, section D, with cause, present coverage and how each is closed. All four passed in the isolated hosted-like database; none has been executed on hosted.

## 7. Assessment and recommendation

Assessment: the hosted database accepted Migration A revision 4 without error under hosted privileges, every executed assertion passed, the existing Careers system behaved identically with the new objects present, and the rollback left no trace.

Recommendation: revision 4 is ready for permanent execution, without changes to the SQL, on these conditions:

1. Explicit approval by Elias for the permanent run.
2. The file executed is the unchanged revision 4 (same content as rehearsed).
3. Immediately before: the read-only fingerprint is taken again and must equal the values above.
4. Immediately after: read-only post-execution checks (15 tables, 13 functions and the new role present with the expected owners and permissions; anonymous access refused on every new table and function through the public interface; existing-object and record fingerprints unchanged; role check with the corrected ordering).
5. The four limitations in section D remain open and are closed on hosted with fictional data before the launch gate.

Not verified: the raw rehearsal output (only its reported summary); real concurrency on hosted; anything that depends on functions, storage or the scheduler, which do not exist yet. Known and unchanged: leaked-password protection is off in Supabase Auth.

Cost: none. No service, subscription or billing was activated.
