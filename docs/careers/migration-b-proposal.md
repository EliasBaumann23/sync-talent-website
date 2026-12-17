# Migration B — application method on vacancies: proposal (revision 1)

Date: 17 December 2026. Status: **proposal only. Nothing has been executed on the hosted database**, including no rehearsal and no temporary account. Authorized expenditure: USD 0; expected cost: USD 0.

Files delivered with this proposal:

| File | Purpose |
| --- | --- |
| `proposed-applications-migration-b.sql` | The complete proposed migration (183 lines, one transaction) |
| `migration-b-hosted-rehearsal.sql` | The prepared rollback rehearsal (1,159 lines). Complete except for four temporary identities, which do not exist yet; it refuses to start without them |
| `migration-b-fingerprint.sql` | Read-only, deterministic fingerprint of every Careers object |
| `migration-b-postcheck.sql` | Read-only verification after the rehearsal and after the permanent run |
| `tests/careers/hosted_b/` | Sources of the rehearsal and the local runner |

## 1. Functional and technical proposal

### 1.1 What it does

Every vacancy receives an **application method**: `native` (the SYNC TALENT application form) or `external` (an approved HTTPS address).

| Rule | Where it is enforced |
| --- | --- |
| Existing vacancies become `external` and keep their address, dates, status and history exactly as they are | Column added with a fixed value; no existing row is processed by any rule, no history event is written |
| New vacancies are `native` unless stated otherwise | Column default |
| Only the two methods exist | Table constraint |
| An external vacancy needs a valid HTTPS address to be active — the same rule and the same message as today | `careers_validate_job()` |
| A native vacancy needs no address and may not store one | `careers_validate_job()` and a table constraint |
| A native vacancy cannot be active while native applications are switched off | `careers_validate_job()` |
| A web application is recorded only for an active, unexpired, native vacancy, and only while native applications are switched on | `careers_validate_application()` |
| The public feed states the method and shows an address only for an external vacancy | `careers_public_payload()` |

### 1.2 The switch for native applications

Native applications are switched **off**, and the switch is deliberately not a stored setting. It is a database function that returns a fixed value:

```sql
CREATE FUNCTION public.careers_native_applications_enabled() RETURNS boolean ... AS $$ SELECT false $$;
```

There is no table row, policy or API request that can change it, for any role, including Admin and the backend key. Switching native applications on is a future three-line migration that needs your explicit approval, after the form, the Edge Functions, secure storage, the privacy notice and the security controls are in place and accepted. I chose this over a settings table because a table would need its own permissions, policy and audit rules, and would create exactly the path that must not exist.

While the switch is off: no native vacancy can be published, reactivated or edited as active, and no web application can be recorded for any vacancy, by any caller.

### 1.3 Rules for switching between methods

The rules are checked against the vacancy as it will be saved, so the same rules apply to creating, editing and switching.

| Change | Draft, On hold, Closed, Archived | Active |
| --- | --- | --- |
| External → Native | Allowed if the address is cleared in the same save | Allowed only if native applications are on and the address is cleared in the same save |
| Native → External | Allowed; an address may be added now or later | Allowed only with a valid HTTPS address in the same save |
| Native, adding an address | Refused | Refused |
| External, removing the address | Allowed | Refused (as today) |

Who may switch: unchanged boundaries. Editors may change the method on Drafts only; Admins on any vacancy; only Admins publish. A method change is recorded in the vacancy history as an `updated` event with the person and time, like any other edit today. Applications already received stay attached to the vacancy when its method changes.

### 1.4 What is intentionally not included

No new table, role, policy, trigger or index. No change to the history function, the public reading function, lifecycle, expiry, salary, client confidentiality or approval rules. No frontend, bucket, Edge Function, scanner, email, backup or schedule.

## 2. Existing database objects affected

| Object | Change | Why it is necessary | Backward compatibility |
| --- | --- | --- | --- |
| Table `careers_jobs` | New column `application_method` (text, required, default `native`); two constraints | The method has to be stored on the vacancy | Existing rows are filled with `external` without firing a trigger: no rule runs, `updated_at` and history are untouched. Table owner, permissions, row security and the three policies are unchanged; the column inherits the table's permissions (no column-level grant). Saves that do not mention the method keep working for existing vacancies |
| Function `careers_validate_job()` | Body replaced. Two passages added, marked "Migration B"; every other line is byte-identical to the installed function | The address rule must depend on the method, and native publication must be blocked | The external branch is the existing rule and message, unchanged. Owner, permissions, settings and trigger are untouched |
| Function `careers_public_payload()` | Body replaced: one key added (`application_method`), `application_url` shown only for `external` | The public site must know which method applies, and a native vacancy must never publish an address | All 32 existing keys are kept with the same values for existing vacancies. The current site ignores the extra key |
| Function `careers_validate_application()` (Migration A) | Body replaced: one condition extended, marked "Migration B" | Closes the Migration A requirement "only native vacancies accept web applications" in the database itself | No application exists. Records entered as `manual` or `historical_import` are not web applications and behave as before |
| Table `careers_public_positions` | Stored public copies of active vacancies rebuilt once with the new allowlist | So that every public copy carries the method | Hosted has no public copy today (0 rows); the statement changes nothing there. Tested locally with a published fictional vacancy: identical apart from the added key |
| New function `careers_native_applications_enabled()` | Created; callable by signed-in users and the backend, not by anonymous visitors | Section 1.2 | New object |

Not modified: `careers_sync_public_and_audit()`, `careers_public_jobs()`, `careers_role()`, `careers_actor()`, all other Migration A objects, all policies, triggers, indexes and roles.

Read-only facts taken from hosted on 17 Dec 2026 for this assessment (three read-only queries, nothing written): one vacancy (Draft, no address), no public copy, no application; the three functions to be replaced are byte-identical to the text this migration was derived from; the migration owner bypasses row security and is not a superuser.

## 3. Security and permissions

| Concern | Assessment |
| --- | --- |
| Enabling native applications prematurely | Not possible through the API. The switch is a function owned by the migration owner; replacing, renaming, dropping or re-owning it was refused for anonymous, signed-in outsider, Editor, Admin and backend (test B11) |
| Bypassing through direct API requests | The rules live in triggers that fire for every caller, including the backend key. Anonymous visitors have no permission on `careers_jobs` or `careers_applications` at all (unchanged) |
| Existing row security and permissions | No policy, grant or owner changes. The migration asserts this itself before committing, and the fingerprint confirms it (section 7) |
| Confidential client information | The public allowlist gains one non-confidential value. The existing verbatim leak check still covers the external address and instructions (test B13). A native vacancy publishes no address |
| Private application records and internal configuration | No change to any application table. The switch reveals one true/false value to signed-in users; anonymous visitors cannot call it |
| Admin and Editor boundaries | Unchanged: Editors Drafts only, sensitive fields and publication Admin only (tests B10, E04) |
| Function hardening | The new function has a fixed `search_path`, runs with the caller's rights, and is not inlined into cached plans, so a later change takes effect immediately |

Carried forward unchanged: every item in `applications-acceptance-requirements.md` (sections A–D), including tests 06, 20, 30 and 39 and the production-readiness conditions. Migration B adds section E there.

## 4. Acceptance test matrix

Run so far: **only in the isolated, hosted-like local database** (PostgreSQL 17.12, non-superuser owner, hosted default privileges), as one rolled-back transaction, with fictional data. Result: 77 groups — 72 passed, 4 partial (06, 20, 30, B17), 1 not executed (39), 0 failed (corrected 17 Dec 2026: an earlier revision of this line said 78/73 by counting the replaced Migration A check X4 as well as its replacement B20; 20 Migration B + 42 Migration A + 12 earlier Careers + 3 environment checks = 77). The 20 Migration B groups contain 164 individual checks.

| Your requirement | Tests | Local result |
| --- | --- | --- |
| Backward compatibility of existing vacancies | B01 (every row, event and public copy unchanged), B02 (published vacancy still public with its address), B03 (edit, pause, reactivate, first publication, close, and saves that never mention the method) | Pass |
| Default method for new vacancies | B04 (Admin, Editor, backend) | Pass |
| Native and external validation | B05 (only two values), B06 (native never stores an address), B07 (nine invalid addresses refused, valid one accepted) | Pass |
| Switching between methods | B09 (off), B18 (on, published vacancy both directions) | Pass |
| Publication safeguards | B08 (native cannot be published, reactivated or inserted as active while off), B19 (switching off again) | Pass |
| Admin, Editor and anonymous permissions | B10, B11, B16 | Pass |
| Confidentiality | B13 | Pass |
| Public projection and RPC | B02, B13 (exact list of 33 keys), B16 | Pass |
| Compatibility with Migration A | B12 (no web application while off), B17 (native active only), all 42 Migration A groups re-run unchanged with native vacancies | Pass; B17 partial (expired vacancy, same reason as test 06) |
| Existing Careers regression tests | E01–E12, X1–X3 unchanged | Pass |
| Atomic execution and rollback | Induced failure before commit, failing end-state assertion, second application, full rehearsal: fingerprint identical to before in each case | Pass |
| Structure | B15 (exactly 3 lines replaced and 4 added in the fingerprint; the three functions differ in text only), B20 | Pass |
| Line-ending independence | Whole rehearsal converted to CR+LF: same results, same fingerprint | Pass |

Tests B16–B19 need native applications switched on. Inside the rehearsal this is simulated by replacing the switch as the migration owner — the only route that exists — and it is rolled back with everything else.

Not tested anywhere: real concurrency (unchanged from Migration A), and behaviour on hosted.

## 5. Hosted rollback rehearsal strategy

Not started. On your separate authorization:

1. Read-only: run `migration-b-fingerprint.sql` and `migration-b-postcheck.sql`; record the values.
2. Create four temporary Auth accounts (`rehearsal-*@example.invalid`, no email sent, sign-in blocked) and insert their identifiers and the fresh fingerprint into the rehearsal script. Nothing else in the script changes; you receive the final file for review before it runs.
3. One run, by you in the SQL Editor or by me through the migration tool, as you decide. The script has no `COMMIT`, always ends by raising `REHEARSAL_RESULT`, and is followed by `ROLLBACK`. It refuses to start if the identities are missing, already hold a Careers role, a rehearsal vacancy exists, or Migration B is already installed. Existing triggers are never switched off.
4. Read-only: `migration-b-postcheck.sql`; every value must equal step 1.
5. Delete the four accounts, whatever the outcome, and confirm only your account remains.
6. Report every result, including the printed "FINGERPRINT AFTER MIGRATION B".

## 6. Fingerprint method (as you instructed)

One line per object: tables, columns, defaults, constraints, indexes, policies, triggers, functions (signature, owner, permissions, security mode, volatility, settings, text), Careers roles, memberships, default privileges and the schema's permissions. Function text is hashed with carriage returns removed; lines are sorted in byte order. The same query is used read-only, inside the rehearsal and after the permanent run. The permanent installation is compared **only** with the value printed by the hosted rehearsal.

Current hosted value (read-only, 17 Dec 2026): `31ee9763f50ef95cc8e39f4b793cd317 (586 lines)`. Expected after Migration B: 590 lines. The value depends on the default `search_path`, which each run reports.

## 7. Pre- and post-execution verification (permanent run, when authorized)

Before: fingerprint and post-check read-only; must equal the values recorded after the rehearsal. The SQL file must be byte-identical to the rehearsed one (checksum), with no carriage returns.

After, read-only:

| Check | Expected |
| --- | --- |
| Fingerprint | Exactly the hosted rehearsal's "FINGERPRINT AFTER MIGRATION B" |
| `method_column`, `switch_function`, `new_constraints` | 1, 1, 2 |
| Text of the three replaced functions and the switch | The checksums listed in the post-check file |
| Every existing vacancy | `external`; record checksum unchanged; `updated_at` unchanged; no new history event |
| Native applications | Off |
| Administrator account, roles, memberships, record counts, buckets, extensions | Unchanged |
| Public feed with the publishable key | HTTP 200; private tables still refused |

Any difference: stop and report; no corrective migration without your approval.

## 8. Dependencies, limitations and risks

1. **The current vacancy editor does not know the method (decision needed).** After Migration B, a vacancy created in today's editor is native: it cannot hold an external address and cannot be published. Existing vacancies are unaffected. Recommended: authorize, together with the execution of Migration B, a small change to the editor — an "Application method" choice, with Native shown as not yet available. Alternative: keep `external` as the database default until the form is launched (a one-word change to this migration), which departs from your stated requirement.
2. Hosted behaviour is unproven until the rehearsal. The first Careers migration behaved differently on hosted once.
3. Switching native applications off after launch leaves published native vacancies listed; they refuse applications and can only be paused or closed until it is on again (test B19). The public form must show this state.
4. The vacancy history records a method change as `updated`, without naming the field — as for every edit today. Naming it would mean changing the history function, which I left out as not strictly necessary.
5. The database gates the application record. Issuing an upload slot for a non-native vacancy must also be refused by the Edge Function (added to the acceptance requirements).
6. Records entered by the backend as `manual` or `historical_import` are not restricted by the method (unchanged Migration A behaviour; no such route is built).
7. An expired native vacancy cannot be tested inside one transaction (B17 partial), as with test 06.
8. The migration takes a brief exclusive lock on `careers_jobs` (one row today); it gives up after five seconds rather than wait.
9. The public site needs no change for this migration: native vacancies cannot be public yet. The site's handling of native vacancies belongs to the form phase.

## 9. Costs

| Item | Cost |
| --- | --- |
| Implementation (migration, tests, rehearsal) | USD 0 beyond existing tooling |
| Recurring operation | USD 0: no service, storage, compute or subscription is added |
| Rehearsal | USD 0: four temporary accounts on the existing project, deleted afterwards |

No paid dependency, upgrade, billing activation or infrastructure. The cost register is unchanged.

## 10. Hosted rollback rehearsal — actual results (17 Dec 2026)

Run by Elias in the Supabase SQL Editor with `migration-b-hosted-rehearsal.sql` (SHA-256 `f9af22e9…7f73`); result reported by him, not observed by the agent.

| Item | Hosted result |
| --- | --- |
| Test groups | 77: 72 passed, 4 partial (06, 20, 30, B17), 1 not executed (39), 0 failed — identical to the practice run |
| Termination | Intentional `P0001 REHEARSAL_RESULT`, then rollback |
| Fingerprint before Migration B | `31ee9763f50ef95cc8e39f4b793cd317 (586 lines)` |
| Fingerprint immediately after Migration B | `797c01db22ed77be5be29cf5815090b2 (590 lines)` — **the definitive reference for the permanent installation** |

Read-only verification afterwards (`migration-b-postcheck.sql`, unchanged, run by the agent):

| Check | Expected | Actual |
| --- | --- | --- |
| `fingerprint` | `31ee9763f50ef95cc8e39f4b793cd317 (586 lines)` | identical |
| `search_path` | `"$user", public` | identical |
| `method_column`, `switch_function`, `new_constraints` | 0, 0, 0 | 0, 0, 0 |
| `replaced_functions` | the three original checksums | identical (`8780476e…`, `d21fa66a…`, `06bfe360…`) |
| `rehearsal_vacancies`, `rehearsal_clients`, `rehearsal_notices` | 0, 0, 0 | 0, 0, 0 |
| `record_counts` | `1,2,0,1,1,0,0,0` | identical |
| `vacancy_records` | value taken before | `d298c7094a4ea8024297754a52a64c36` — no checksum was recorded before the rehearsal (discrepancy in the preparation, see below) |
| `careers_staff` | `admin:true:e.baumann@sync-talent.io` | identical |
| `careers_roles` | the four `sync_careers_*` roles | identical |
| `leftover_locks`, `prepared_transactions`, `scheduler_extensions`, `storage_buckets` | 0, 0, 0, 0 | 0, 0, 0, 0 |
| `auth_accounts`, `temporary_accounts` | 1, 0 after deletion | 5, 4 before deletion; 1, 0 after |

Discrepancy: the vacancy record checksum was not captured before the rehearsal, so it cannot be compared as a checksum. Substitute evidence: the single vacancy is still a draft, its `updated_at` and the newest history event are both 17 Dec 2026 03:41:43 UTC (hours before the rehearsal), and the counts are unchanged. `d298c7094a4ea8024297754a52a64c36` is now the recorded baseline for the permanent run.

Cleanup: the four `rehearsal-b-*@example.invalid` accounts were each confirmed by address and deleted through the Auth administration interface (four successes). One account remains: `e.baumann@sync-talent.io`.

Public access with the publishable key: vacancy feed HTTP 200 (empty list, as before); seven private tables refused (401); the switch function does not exist (404). The public Careers page loads.

Additional expenditure: USD 0. Permanent Migration B and the editor adjustment are not started and wait for explicit authorization.

## 11. Permanent execution and editor adjustment (17 Dec 2026, authorized by Elias)

Pre-checks (read-only): fingerprint `31ee9763f50ef95cc8e39f4b793cd317 (586 lines)`, vacancy checksum `d298c7094a4ea8024297754a52a64c36`, Migration B objects absent, no rehearsal accounts or records, migration body contained verbatim in the rehearsed script. All as required.

Execution: once, through the migration tool, as the reviewed file (one `BEGIN` … `COMMIT`, end-state assertions silent). Recorded as `supabase/migrations/20261217215111_c9067d93-da69-4ee4-af08-de983aa3cc78.sql`, identical to the reviewed file except a missing final line break.

| Post-check | Result |
| --- | --- |
| Fingerprint | `797c01db22ed77be5be29cf5815090b2 (590 lines)` — equal to the hosted rehearsal |
| Replaced functions | `a6d64b09…`, `719db4e6…`, `46c05884…` as listed in the post-check file |
| Column default / constraints / switch | `native` / 2 / returns false; callable by signed-in staff and the service only |
| Existing vacancy | `external`, still draft; checksum `d298c709…` unchanged; full record excluding the new field unchanged (`3b313f7a…` before and after); history unchanged (`2fb155ee…`) |
| Counts, staff, accounts, roles, buckets, extensions | `1,2,0,1,1,0,0,0`; one administrator; 1 account; unchanged |

Editor adjustment: Application method selector (Native default for new, saved value for existing); external address field shown and checked for https only for External; confirmation before a switch to Native removes an address; note that native applications are not available; Publish disabled for Native in the editor and not offered in the positions list; the preview hides an address for Native. Rules covered by two added unit tests (19 pass).

Acceptance (portal driven in a browser plus direct database requests, fictional `acceptance-b-*` data, one temporary Admin and one temporary Editor): existing vacancy shows External; native draft created and edited; external draft created and edited; switching both ways including "Keep External"; `http://` address refused, `https://` saved; native publication refused by the interface and by the database; an address on a native vacancy refused by the database; Editor creates and edits drafts but cannot publish, change public salary or delete; public Careers page loads, feed HTTP 200 and empty. Not executed: an actual external publication with fictional data, because it would appear on the public site; that path is covered by the rehearsal.

Cleanup: 4 fictional vacancies, their 7 history entries and the 2 temporary staff entries removed by privileged SQL (history entries cannot be removed any other way); both temporary accounts deleted. Final state identical to the post-check table above.

Open: requirements A to E, including 06, 20, 30, 39 and B17. Native applications remain off. Additional expenditure USD 0.
