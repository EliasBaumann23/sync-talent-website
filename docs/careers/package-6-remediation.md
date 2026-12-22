# Package 6 remediation package (22 Dec 2026, UTC)

Prepared and validated locally. Nothing in it is deployed, migrated or executed on the hosted project.
Status words: O = observed on hosted, L = passed on the local simulation only, NV = not verified, NE = not executed.

## 1. Hosted facts this package starts from (O, read-only)

| Fact | Evidence |
| --- | --- |
| Backup store configured after re-entering endpoint and bucket | `cv_backup` 17:38:09 UTC: succeeded, 2.34 s (the unconfigured runs took 0.11 to 0.27 s); operator answer `exported:112, configured:true` |
| Export complete | the 16 exported tables hold 112 rows now |
| Erasure records missing in the store | ledger: 5 `anonymized`, 5 `full`; written while the store was unconfigured |
| Project closed | applications off, `acceptance-test-run-1` archived, 1 account, 0 stored files |
| Email | 4 emails accepted by the provider at 17:22 UTC (one attempt each, provider id stored); 4 stopped by erasure before sending |

## 2. Corrections (source in `supabase/staged-functions`, not deployed)

| # | Change | Where |
| --- | --- | --- |
| 1 | The five backup settings are trimmed (spaces, line breaks, trailing `/`) and validated strictly; every unusable one is named, by name only | `backup.ts` `backupSetup`, `s3.ts` `r2Problems`, `runtime.ts` |
| 2 | The backup key must be standard base64 of exactly 32 bytes; checked at start, not only when encrypting | `backup.ts` `backupKeyBytes` |
| 3 | A missing or invalid set-up makes `cv_backup` and `backup_verify` a FAILED run with `backup_not_configured` or `backup_config_invalid` in the run register | `backup.ts`, `housekeeping.ts` `lockedRun` |
| 4 | Every run answers `outcome`: `succeeded`, `failed` or `skipped` (another run holds the lock, nothing recorded). The operator endpoint answers HTTP 500 and `ok:false` for a failed process | `housekeeping.ts`, `careers-housekeeping/index.ts` |
| 5 | Erasure is refused (`ledger_unavailable`, HTTP 503, nothing changed, retryable) also when the store is not set up, not only when it is unreachable | `erasure.ts` |
| 6 | During an outage an Admin may repeat the request with an explicit acknowledgement. The erasure then runs in the live systems and answers `backup_record: pending`, never as complete. Automatic retention erasures never do this | `erasure.ts`, `staff.ts`, erase dialog |
| 7 | The daily backup run writes every erasure record the store lacks, before the export (previously only the weekly check did) | `backup.ts` `rewriteErasureRecords` |

Decision for Elias in point 6: between the acknowledged erasure and the next successful backup run (at most a day once
the store is back), a total loss of the database followed by a recovery from an older export would not know that
erasure. Without point 6, an outage blocks every erasure until the store returns. Point 6 can be left out of the
deployment by not using the dialog option; the backend accepts it only from an Admin.

Not changed: database schema, scanner, application form, download path. Email keeps its "not configured = nothing sent,
run succeeded" behaviour; the same weakness exists there and is listed under open points.

## 3. Local validation (L)

| Suite | Result |
| --- | --- |
| Backend, application path (`tests/careers/apply/run.sh`, part 1) | 49 of 49 |
| Backend, Package 5 incl. new E17 (settings, key, outcomes, erasure during outage, reconciliation) | 16 of 16 |
| Staff screens (`tests/careers/recruiter/run.sh`) | 22 passed |
| Unchanged full acceptance sequence | 31 passed, 0 failed, 3 not executed (S06, K01, R01, as before) |
| Targeted acceptance (`run_local.sh targeted`) | 18 passed, 0 failed, 0 not executed |
| Recovery drill against a directory standing in for the store | 20 of 20; stops at the ledger when erasure records are missing; stops with a wrong key |
| Site unit tests (`tests/careers`) and build | 55 passed; build OK |

Test harness repair: `apply/run.sh` no longer skipped Migrations D to F on the local database (it had, since the hosted
migration records were added to the repository). `bootstrap_local_db.sh` now also runs without root (tested as `nobody`).

NV: Cloud Shell specifics of `recovery-drill.sh` (installing PostgreSQL with `apt-get`, `npx bun`) and of
`gcp-operator.sh start/stop` (tmux, gcloud); the storage upload, read and delete requests of the targeted script against
the hosted storage service; everything hosted.

## 4. Targeted hosted acceptance (`acceptance-targeted.ts`, checks T01 to T13, F10 to F12)

No form, no bot check, no workstation: three fictional documents (two clean, one with the harmless antivirus test
string) are taken in with the backend key through the database's own intake operations, under a new fictional
vacancy `acceptance-test-run-2`. Nothing that passed on 22 Dec is repeated.

| Check | Covers | Earlier id |
| --- | --- | --- |
| T03, T04 | scanner releases the clean CVs; antivirus verdict `infected`, never released, no download | S03 (A03 stays NE: the form was not used for that file) |
| T05, T06, T10 | encrypted copy per released CV; erasure removes the copy | K01 |
| T07, T08 | a deleted stored CV is restored byte for byte; an erased and an unreleased document are refused | new |
| T09 | new export after the erasure; backup check succeeds (export opens, records complete, ledger consistent) | new |
| T11 | the four scheduled processes ran from the scanner trigger in the window | M01 |
| T12 | both emails of one application accepted by the provider once | M02 |
| T13, F10 to F12 | everything erased, contained, integrity as before | Z01, X, F |

## 5. Evidence for the checks that cannot run on hosted

| Check | Local evidence (real database and rules, stand-in worker) | Residual hosted risk |
| --- | --- | --- |
| S04 interrupted release | P12 passed | timing only; the hosted scanner completed 3 releases normally on 22 Dec (S01, D01) |
| S05 abandoned lease | P03, P04 passed | lease times are database rules, identical on hosted (fingerprint compared on 22 Dec, not re-run since; no migration since) |
| S06 late result refused | P05 to P09 passed | needs the scanner's Google identity; `gcp-qualify.sh` QUALIFIED on 22 Dec covers the identity path |
| R01 retention expiry | E05 passed with a controlled clock | first real expiry is 12 months after a vacancy closes; the daily `retention_check` run is covered by T11 |

## 6. Execution sequence

Owner = Elias. Each hosted step needs his explicit authorization; steps 1 to 3 need no window.

| # | Who | Step |
| --- | --- | --- |
| 1 | Owner, Cloud Shell | Upload and unzip the package; `bash deploy/careers-applications/gcp-operator.sh scheduler` (expected: `PAUSED`, temporary jobs `none`) |
| 2 | Owner, Cloud Shell | `bash deploy/careers-applications/gcp-operator.sh reconcile`; send the three answer lines |
| 3 | Owner, Cloud Shell | `bash deploy/careers-applications/gcp-operator.sh drill`; send the PASS/FAIL lines |
| 4 | Owner, Windows | Decision on the fail-closed correction; if yes, deploy with the existing script from the new package folder and send its output. Rollback: run the same script from the Package 5 rev1 folder |
| 5 | Owner | Authorize the targeted run; any time after 02:28 UTC on 23 Dec (20:28 on 22 Dec, Mexico City), so that the daily processes are due |
| 6 | Lovable | `baseline`, `prepare`, then `acceptance-targeted-open.sql` |
| 7 | Owner, Cloud Shell | `bash deploy/careers-applications/gcp-operator.sh start`; write "targeted loop started" |
| 8 | Lovable | `run`; sends three document ids at T07 |
| 9 | Owner, Cloud Shell | `bash deploy/careers-applications/gcp-operator.sh restore <Z> <X> <Y>`; send the three lines |
| 10 | Lovable | rest of the run, `acceptance-teardown.sql`, `finish`, report |
| 11 | Owner, Cloud Shell | `bash deploy/careers-applications/gcp-operator.sh stop`; send the output |

Interruption at any point: `acceptance-emergency-stop.sql` first (unchanged), then `acceptance-recover.sql`,
`acceptance.ts cleanup`, `acceptance-teardown.sql`.

## 7. Cost

No new service, plan or billing activation. Cloud Shell and the temporary PostgreSQL in it cost nothing. The targeted
run adds a few encrypted objects of a few hundred kilobytes to R2 and about 120 scanner starts; both are expected to
stay inside the allowances already in `docs/infrastructure-cost-register.md` (NV against an invoice).

## 8. Open after this package

1. Email has the same "not configured counts as success" behaviour as the backup had. Proposed, not built.
2. A03: the antivirus document through the public form stays NE; T04 covers the verdict, A01 and A02 the form.
3. Function fingerprint not re-run since 22 Dec 03:40 UTC (no migration since).
4. Supabase Free plan decision before launch (cost register, unchanged).
