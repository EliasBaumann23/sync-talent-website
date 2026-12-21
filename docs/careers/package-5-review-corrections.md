# Package 5 final review: corrections, 21 Dec 2026

Local work only. Nothing was deployed, no hosted migration was executed, no hosted record was created, no secret was
read or requested. Two read-only queries were sent to the hosted database (permissions and state; section 6).

## 1. Findings and resolutions

### A. Emergency shutdown of the acceptance run
**Finding confirmed.** `acceptance-teardown.sql` refused as a whole while a fictional application was not erased, so
an interrupted run could leave native applications switched on.

**Resolution: containment and clean-up are separate.**

| Layer | What | Needs |
| --- | --- | --- |
| Containment, SQL | `acceptance-emergency-stop.sql`: native applications off (Migration B text), fictional vacancies closed, temporary staff deactivated. Never refuses, repeatable; the switch goes off first and stays off even if a later step fails | nothing from the run |
| Containment, in-band | `acceptance.ts contain`: closes the fictional vacancy and deactivates the temporary staff with the backend key. `run` does it itself when it ends, fails or is interrupted | backend key |
| Proof | `acceptance.ts contained`: state, and refused submissions for a visitor and the temporary Admin | |
| Clean-up | `acceptance-recover.sql` (reactivates only the temporary Admin, only while contained), `acceptance.ts cleanup` (real erasure path; works without the state file), `acceptance-teardown.sql`, `acceptance.ts finish` | authorization |

`acceptance-teardown.sql` now starts with the same containment, word for word, and only its second part refuses.
Temporary registrations are deactivated, not deleted, so the authorized clean-up stays possible; Elias's own Admin
registration is never touched, and he can also erase the labelled fictional applications from the recruiter screen.

### B. Consistent database backups
**Finding confirmed**, and demonstrated (test E13): with table-by-table reading, one submission between two reads
leaves a document in the export whose application is not in it.

**Resolution: Migration F**, function `careers_export_snapshot()`: all exported tables in one SQL statement, therefore
one database snapshot. The export and the daily inventory are both built from that one snapshot. There is no
table-by-table fallback: without the function nothing is stored and the run reports the failure.

Why a migration: the backend reaches the database through an interface that has no transaction across several
requests. Access is not widened: invoker function, callable by the backend role only, and the migration refuses to
commit unless that role can already read every exported table (true on hosted today, read-only check).
The public list is now exported too (16 tables), so a recovery restores it exactly.

### C. Durability of the erasure ledger
**Finding confirmed.** An erasure after the last daily inventory existed only in the database.

**Resolution.** Every erasure is first written to the backup store as its own encrypted record (`erasure/a/<application>`,
`erasure/c/<person>`: identifiers, scope, reason, time), read back, and only then is anything changed. A recovery reads
all records from the store (`backup-tool ledger`) and applies them to the export.

Fail closed, in both places:
- **Erasure:** if the store does not confirm the record, the erasure is refused (staff see 503) and nothing has changed.
  **Behaviour change:** an erasure can no longer complete while the backup store is unreachable.
- **Recovery:** no ledger file is written if the store cannot list or return a record, a record is damaged, renamed,
  foreign or unreadable with the key, the listing changes while it is read, or the export knows an erasure that has no
  record. `scrub` accepts only that ledger, built for that export; `sql` accepts only a scrubbed export.

The weekly check rewrites and reports a record the store lost. The person record follows its application in a
recovery by the same rule as in the live system.

**Residual risk, stated plainly:** if the store itself loses a confirmed record of an erasure made after the last
export, and the database is lost before the weekly check, nothing can detect it. It requires data loss inside the
backup store.

### D. Deployment source verification
**Finding confirmed.** A shared module missing from the deployment was not detected, and a rollback whose delete
failed still printed success.

**Resolution.** Per function, the script computes the required file set (its folder and every module imported,
directly or indirectly), downloads into an empty folder and compares in both directions: missing, changed and
unexpected files fail, as do failed, empty and partial downloads; success needs the full count. An incomplete package
is refused before anything is deployed. `-Rollback` reports success only after it has read the function list
(`careers-staff` absent) and compared the three restored functions with the saved ones; one failed step no longer
stops the restoration of the others, and it ends with "ROLLBACK INCOMPLETE" and a non-zero exit.

### Additional acceptance requirements

| Requirement | How |
| --- | --- |
| Only fictional applications during the window | Migration F trigger: while a fictional vacancy is active no other native vacancy can become active, and the reverse. The setup script proves it inside its own transaction (a probe row that is rolled back). Checks V05, G01, G02 |
| No accidental activation of real native vacancies | the same trigger, for the backend, Admins and Editors (E11, rehearsal F04/F05) |
| Scheduler stays paused | unchanged: the Cloud Shell script uses a temporary job and verifies the production job paused before and after |
| Fictional records and emails do not affect figures or real candidates | counters exclude them (Z02); G01 checks that no email was queued for a real application; hosted candidate addresses are Resend's own test address `delivered+...@resend.dev` (an invented domain is refused by Resend or bounces) |
| Resend and R2 on hosted | M02 and K01 in the authorized run |
| Recovery drill | executed locally end to end (E16); hosted drill prepared, `backup-and-recovery.md` section 6 |

## 2. Changed files

| Area | Files |
| --- | --- |
| Required migration | **new** `docs/careers/proposed-applications-migration-f.sql`, `migration-f-postcheck.sql`, `tests/careers/hosted_f/` (rehearsal builder) |
| Backend | `_shared/careers/backup.ts`, `erasure.ts`, `retention.ts`, `staff.ts`, `s3.ts`, `runtime.ts`, `careers-staff/index.ts` |
| Recovery tool | `scripts/careers/backup-tool.ts`, **new** `scripts/careers/dir-store.ts` |
| Deployment | `deploy/careers-applications/supabase-deploy-package5.ps1`, `README.md` |
| Acceptance | `acceptance/acceptance.ts`, `acceptance-setup.sql`, `acceptance-teardown.sql`, **new** `acceptance-emergency-stop.sql`, `acceptance-recover.sql` |
| Tests | `tests/careers/apply/package5.ts` (E07, E11, E12 adapted; E13, E14, E16 new), `apply/run.sh`, `recruiter/run.sh`, `bootstrap_local_db.sh`, `acceptance/run_local.sh`, `acceptance/local-stack.ts`, **new** `acceptance/run_interruptions.sh`, `recovery/fresh_database.sh`, `deploy/run.sh`, `deploy/standin-npx.py` |

Not changed: Migrations D and E, the scanner container, `careers-apply` logic, the site.
Migration order on hosted is now D (installed), E, F.

## 3. Test results (all local or simulated)

| Suite | Result | Kind |
| --- | --- | --- |
| Interruption of the acceptance run: 8 scenarios, 84 checks (after identities; after setup; with a blocked stop step; application in quarantine; error inside the run; teardown too early; released CV with the state file lost; half-erased) | 8 of 8 pass | executed, local simulation |
| Acceptance sequence, uninterrupted, 34 checks | 31 pass, 0 fail, 3 not executed (S06, K01, R01, as before) | executed, local simulation |
| Migration F rollback rehearsal, 7 groups, LF and CR+LF | 7 full, 0 failed; fingerprint restored | executed, local hosted-like database |
| Backend suite | 49 of 49, plus Package 5 group 15 of 15 (E13 snapshot under load, E14 erasure and database loss, E16 recovery drill are new) | executed, local database |
| Recruiter data access | 22 of 22 | executed, local database |
| Deployment and rollback script | 20 of 20 (11 negative) | simulated, stand-in CLI |
| Site unit tests; function type checks; site build | 55 of 55; clean; OK | executed |
| Scanner container suites | not repeated: the container is unchanged | |

E13: 13 to 16 snapshots taken while 10 applications arrived, were released, had consents withdrawn and 5 were erased; none partial.
E14: store refusing, not confirming and down at erasure; 9 ways of an incomplete record set at recovery, each refused.
E16: fresh second database; erased person absent; two CVs restored byte for byte; access opened last.

## 4. Limitations

- Migration F has not run on hosted. Its hosted rehearsal file is built after Migration E is installed, because it starts from that fingerprint.
- Real Resend and R2 behaviour, including whether the R2 token may list objects, is hosted-only.
- **Recovery on a real Supabase project is not verified.** The load suspends the record rules for one transaction. The read-only role I can use on hosted is refused that setting; whether the migration role may use it is NOT VERIFIED and is the first thing the hosted drill must show.
- Recreating staff sign-in identities with their original ids on a new project is NOT VERIFIED; the load refuses without them.
- The recovery point is the last daily export: an application received after it is lost with the database. CVs still in quarantine are not backed up.
- The folder layout of a real `supabase functions download` is still unverified. A difference fails the comparison; it cannot pass falsely.
- `acceptance.ts contained` sends refused application requests, which add rows to the rate-limit table (removed by the daily purge).

## 5. Owner-side configuration as reported by Elias (not verified by me, no secret seen)

Resend: domain `mail.sync-talent.io` verified, sending-only key, sender `SYNC TALENT Careers <notifications@mail.sync-talent.io>`, reply-to and team address `careers@sync-talent.io`.
Cloudflare R2: bucket `synctalent-careers-backup`, United States, Standard, private, lifecycle 36 days on `db/` and `inventory/` only, token limited to this bucket, USD 5 budget alert.
The lifecycle scope is exactly right: `cv/` and `erasure/` must never expire by rule. Please do not add a rule for them.

## 6. Hosted contact in this cycle

Read-only: the backend role can read all 16 exported tables; Migrations E and F not installed; switch off; 0 applications; 1 vacancy. One read-only probe of the rule-suspension setting was refused for the read-only role (section 4).
