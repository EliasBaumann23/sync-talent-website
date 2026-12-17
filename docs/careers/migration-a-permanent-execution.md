# Migration A revision 4 — permanent execution report

Executed 17 Dec 2026, 18:38 UTC, on the dedicated SYNC TALENT Careers Supabase project (`whshftshatlasonqjsxe`, PostgreSQL 17.12), under Elias Baumann's written authorization of the same day. Migration A only. Nothing else was executed, provisioned, subscribed, deployed or changed.

**Status: executed and committed. Every post-migration check passed. Additional cost incurred: USD 0.**

## 1. Pre-execution verification (18:24 UTC, read-only)

| Check | Expected | Found | Result |
|---|---|---|---|
| Target project | existing Careers project, 5 Careers tables | `careers_admin_users`, `careers_clients`, `careers_job_events`, `careers_jobs`, `careers_public_positions` | PASS |
| Proposed tables present | 0 of 15 | 0 | PASS |
| Proposed functions present | 0 of 13 | 0 | PASS |
| Proposed restricted role present | 0 | 0 | PASS |
| Functions in `public` | 6 | 6 | PASS |
| Policies / triggers / indexes / role memberships | 14 / 16 / 366 / 27 | 14 / 16 / 366 / 27 | PASS |
| Careers roles (sorted by name) | the three existing | `sync_careers_audit_writer, sync_careers_public_reader, sync_careers_role_reader` | PASS |
| Schema `public` permissions | pre-rehearsal value | identical | PASS |
| Existing structure and permissions fingerprint | `62c6c2108d945d142d3ca750588afc94` | `62c6c2108d945d142d3ca750588afc94` | PASS |
| Existing records fingerprint | `5be3f7ca87322d02266b90e1bb4b1316` | `5be3f7ca87322d02266b90e1bb4b1316` | PASS |
| Administrator account fingerprint | `b4699d42dc0a076f50b9b6a02c19026f` | `b4699d42dc0a076f50b9b6a02c19026f` | PASS |
| Accounts / administrator roles | 1 / 1 | 1 / 1 | PASS |
| Temporary rehearsal accounts | 0 | 0 | PASS |
| Storage buckets, `pg_cron`, `pg_net` | none | none | PASS |
| Migration file identical to reviewed revision 4 | unchanged since the revision 4 commit; body contained verbatim in the rehearsed script | SHA-256 `bdde19b8…11d6cdb`, no uncommitted change, verbatim match (60,757 characters) | PASS |
| Public vacancy feed | HTTP 200 | HTTP 200, empty list | PASS |
| Anonymous access to the 5 existing tables | refused | 401 on all five | PASS |

No discrepancy; execution proceeded.

## 2. Execution

- One transaction: the migration's own `BEGIN` … `COMMIT`. Its closing block of nine self-checks raises an error, which cancels everything, if any anonymous privilege, backend over-privilege, missing row security or leftover temporary membership is found. None fired.
- Result returned by the migration tool: completed successfully.
- No fixtures, temporary accounts or test statements were part of it.
- Recorded as `supabase/migrations/20261217183810_8cade28d-e7ab-49b2-8609-8b91703c248f.sql`. Compared with the reviewed file: identical except that the recorded copy lacks the single line-break character after the final `COMMIT;` (60,773 against 60,774 characters). No SQL difference.

## 3. Post-migration verification (18:39 UTC, read-only)

### 3.1 New objects

| Check | Expected | Found | Result |
|---|---|---|---|
| New tables | 15 | 15 | PASS |
| New functions | 13 | 13 | PASS |
| Tables / functions in `public` in total | 20 / 19 | 20 / 19 | PASS |
| Views, sequences or other relations in `public` | 0 | 0 | PASS |
| New policies | 24 | 24 (38 in total) | PASS |
| New triggers | 27 | 27, all enabled (43 in total) | PASS |
| New indexes | — | 46, none invalid (426 in total) | PASS |
| New constraints | — | 82 check, 18 foreign key, 15 primary key, 8 unique; all validated | PASS |
| Row security on the 15 tables | enabled and forced | enabled and forced on all 15 | PASS |
| Table owner | `postgres` | `postgres` on all 15 | PASS |
| **New-object fingerprint** | `968e0a88d8b8645b4bf763a97766eaf4` | `968e0a88d8b8645b4bf763a97766eaf4` | PASS (see limitation 1) |

### 3.2 Restricted role `sync_careers_app_audit_writer`

| Attribute | Found |
|---|---|
| Can sign in | no |
| Superuser / create roles / create databases / replication / bypass row security | no / no / no / no / no |
| Inherits | no |
| Member of any role | none |
| Roles that can assume it (inherit or set) | none |
| Remaining membership | `postgres`, administration option only (no inherit, no set), recorded automatically by the platform when the role was created; it allows managing the role, not acting as it |
| Owns | the activity writer function `careers_app_audit()` only; no table |
| Schema `public` | use only; create removed |
| Table rights | add rows to `careers_application_events` only |

Role memberships in the database: 28 (27 before, plus the administration-only entry above). Careers roles sorted by name: `sync_careers_app_audit_writer, sync_careers_audit_writer, sync_careers_public_reader, sync_careers_role_reader`.

### 3.3 Effective table privileges

`anon`, and the three earlier Careers roles, hold nothing on any of the 15 tables. Nobody holds TRUNCATE, REFERENCES or TRIGGER.

| Table | Signed-in staff (`authenticated`, further limited by policies) | Backend (`service_role`) |
|---|---|---|
| careers_privacy_notices | read, add | read |
| careers_retention_settings | read; edit `recruitment_months`, `talent_pool_months` | read |
| careers_candidates | read; edit 14 named fields | read, add, edit |
| careers_applications | read; edit `status`, `candidate_id`, `match_status` | read, add, edit |
| careers_application_documents | read 13 named fields only (not the storage location or file hash) | read, add, edit |
| careers_consents | read, add | read, add |
| careers_application_notes | read; add `application_id`, `body` | read; edit `body` only (redaction, limited by trigger) |
| careers_application_events | read | read |
| careers_data_requests | read, add; edit `status`, `due_at`, `outcome_note` | read |
| careers_erasure_log | read | read, add |
| careers_email_outbox | read 9 named fields only | read, add, edit |
| careers_download_grants | read 6 named fields (not the token hash or expiry); edit `used_at` | read, add |
| careers_job_runs | read | read, add, edit, delete |
| careers_apply_limits | none | read, add, edit, delete |
| careers_upload_intents | none | read, add, edit, delete |

### 3.4 Function privileges

| Function | Anonymous | Signed-in | Backend | Runs as |
|---|---|---|---|---|
| careers_actor() | no | yes | yes | caller |
| careers_apply_limit_hit, careers_apply_limits_purge, careers_job_start, careers_job_finish | no | no | yes | caller |
| careers_validate_application, careers_validate_candidate, careers_stamp_staff_row, careers_block_change, careers_guard_note, careers_guard_document, careers_guard_download_grant (trigger functions) | no | no | yes (cannot be called directly) | caller |
| careers_app_audit() (trigger function) | no | no | yes (cannot be called directly) | restricted role `sync_careers_app_audit_writer` |

All 13 have a fixed search path (`pg_catalog`).

### 3.5 Policies (24)

Read for Admin and Editor: notices, retention settings, candidates, applications, documents, consents, notes, activity history, email queue. Read for Admin only: data requests, erasure ledger, all download grants, scheduled runs. Read own download grants: Admin and Editor. Add: notices (Admin), consent withdrawals recorded by staff (Admin), notes (Admin and Editor), data requests (Admin), activity history (restricted role only). Edit: retention settings, candidates, data requests (Admin); applications (Admin and Editor, further limited by trigger); own download grant (Admin and Editor). No delete policy exists on any table. `careers_apply_limits` and `careers_upload_intents` have no policy by design: no staff or visitor access.

### 3.6 Data

| Check | Expected | Found | Result |
|---|---|---|---|
| Retention settings | one row, 12 and 24 months | one row: recruitment 12, talent pool 24 | PASS |
| Rows in the other 14 new tables | 0 | 0 | PASS |
| Fictional vacancy, client or position records | 0 | 0 | PASS |
| Test accounts | 0 | 0 | PASS |

### 3.7 Existing Careers objects

| Check | Before | After | Result |
|---|---|---|---|
| Structure and permissions fingerprint (5 tables, 6 functions, columns, policies, triggers, constraints, indexes, roles, memberships, default privileges) | `62c6c2108d945d142d3ca750588afc94` | `62c6c2108d945d142d3ca750588afc94` | PASS |
| Records fingerprint | `5be3f7ca87322d02266b90e1bb4b1316` | `5be3f7ca87322d02266b90e1bb4b1316` | PASS |
| Administrator account fingerprint | `b4699d42dc0a076f50b9b6a02c19026f` | `b4699d42dc0a076f50b9b6a02c19026f` | PASS |
| Accounts / administrator roles | 1 / 1 | 1 / 1 | PASS |
| Schema `public` permissions | 9 entries | the same 9 plus `sync_careers_app_audit_writer` use only | PASS (expected addition) |
| Storage buckets, `pg_cron`, `pg_net` | none | none | PASS |

### 3.8 From outside, with the public key only

| Check | Result |
|---|---|
| Public vacancy feed | HTTP 200, empty list (no published vacancy) — PASS |
| Read each of the 5 existing tables | 401 on all five — PASS |
| Read each of the 15 new tables | 401 on all fifteen — PASS |
| Write to each of the 20 tables | 401 on all twenty — PASS |
| Call `careers_actor`, `careers_apply_limit_hit`, `careers_apply_limits_purge`, `careers_job_start`, `careers_job_finish` | 401 on all five — PASS |
| Call the 8 trigger functions | 404, not reachable — PASS |

## 4. Security and permissions assessment

The installed structure equals the reviewed and rehearsed design: fingerprint match, forced row security everywhere, nothing for anonymous visitors, column-level limits for staff, explicit backend rights without TRUNCATE, append-only history written solely by a role nobody can assume. Existing Careers objects, records, permissions and the administrator account are unchanged.

## 5. Warnings, discrepancies and limitations

1. The new-object fingerprint was compared with the value from the practice runs in the hosted-like database (`968e0a88d8b8645b4bf763a97766eaf4`). The value printed by the hosted rehearsal is in the `REHEARSAL_RESULT` text ("new-object fingerprint …"), which was not passed on. Elias can confirm it equals the value above.
2. Platform advisor, information level: `careers_apply_limits` and `careers_upload_intents` have row security without policies. Intended: only the backend may use them. No action.
3. Platform advisor, performance, information level: 7 foreign keys without their own index (`careers_applications.repeat_of`, `careers_candidates.merged_into`, `careers_consents.notice_id`, `careers_data_requests.application_id` and `.candidate_id`, `careers_download_grants.application_id`, `careers_upload_intents.job_id`); 2 overlapping read policies on `careers_download_grants` (all grants for Admin, own grants for staff). Irrelevant at the expected volume; part of the reviewed design; not changed.
4. Platform advisor findings that predate this migration and are unchanged: the public vacancy feed function is callable without sign-in (intended); `careers_role()` is callable by signed-in users (required by the policies); leaked-password protection is off in the Auth settings (a dashboard setting; not changed, since no setting change was authorized); the existing `careers_own_role` policy re-evaluates its identity check per row (performance note, one-row table).
5. The backend holds execute on the eight trigger functions through the platform's default privileges. Trigger functions cannot be called directly; identical in the rehearsal.
6. Signed-in staff behaviour on the permanent tables was not exercised: the migration contains no tests, and the rehearsal covered it inside its rolled-back transaction.
7. The recorded migration copy lacks the final line break (section 2).
8. The migration tool labelled the run a "destructive schema change" and suggested publishing. Nothing was removed and nothing was published.

## 6. Outstanding acceptance requirements (unchanged)

- Hosted checks still open: tests 06, 20, 30 and 39 (`applications-acceptance-requirements.md`, section D).
- Mandatory before any real candidate data: atomic application and consent creation, duplicate handling, download token validation, anonymized record protection, authorized erasure, retention enforcement, scanned-file integrity, email idempotency, backup reconciliation, and all end-to-end acceptance tests.

## 7. Costs

Actual additional cost: USD 0. No billing activated, no plan change, no infrastructure, no subscription, no paid dependency. The project stays on Supabase Free.

## 8. Not done (by instruction)

Migration B, Migration C, application form, Applications portal, storage buckets, Edge Functions, scanner, email, backups, schedules, DNS, Netlify, vacancy publication.

## 9. Recommended next step

Migration B (how a vacancy accepts applications), as a proposal with complete SQL, hosted-like tests and a hosted rollback rehearsal, for separate approval. It is the smallest remaining database step and the application form depends on it. Cost: USD 0.
