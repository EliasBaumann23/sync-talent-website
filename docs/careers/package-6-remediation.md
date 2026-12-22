# Package 6 remediation: final readiness report (22 Dec 2026, UTC)

Prepared and validated locally. Nothing in it is deployed, migrated or executed on the hosted project.
Status words: O = observed on hosted (read-only), L = passed on the local simulation only, NV = not verified, NE = not executed.

## 1. Hosted state now (O, read-only, 18:21 UTC)

| Fact | Value |
| --- | --- |
| Native applications | off (`SELECT false`) |
| Fictional vacancies not archived | 0 |
| Accounts / staff / active staff | 1 / 1 / 1 |
| Un-erased applications, live documents, stored files | 0 / 0 / 0 |
| Erasure ledger | 10 entries; their records are NOT in the backup store yet (written while it was unconfigured) |
| Last process run | `cv_backup` 17:38:09, succeeded (first real export, 112 rows) |
| Last migration | 20261222172711 (teardown of run 2); no schema change is part of this package |

## 2. What the package changes (source in `supabase/staged-functions`, not deployed)

### 2.1 Backup fails closed (decision 1)
Settings trimmed and checked strictly, every unusable one named; key exactly 32 bytes; a missing or invalid set-up is a
FAILED run with its reason; every run answers `outcome`; the operator endpoint answers HTTP 500 for a failed process.

### 2.2 Erasure during a backup outage (decision 2)

| Condition set by Elias | Implementation | Evidence (L) |
| --- | --- | --- |
| Admin only, explicitly confirmed | `backup_outage: "acknowledged"`, one exact form; Editor 403; automatic retention erasures never use it | E17, E19 |
| Pending records visible and auditable | Admin view `erasure_records`; note on the erased application and on the Applications page; ledger row with the Admin's id; the record, once written, carries `written_late_at`; the notice in the team mailbox | E19, site test |
| Never reported complete while pending | answer `complete: false`, `backup_record: pending`; complete only when the record is stored and no CV backup copy is left | E19 |
| Retried when the store returns, without waiting for the daily backup | every maintenance trigger (each scanner run) writes missing records first; also daily backup, weekly check, operator task `erasure_records` | E19 |
| Recovery fails closed when completeness cannot be established | the `ledger` command writes nothing without a statement about emergency notices (a file with every notice, or `NONE-RECEIVED`); a damaged notice stops it | E19, drill R05 |
| Total database loss during an outage after an emergency erasure | before anything changes, a notice with the identifiers (no personal data) must be accepted by the email provider for the team mailbox; otherwise the erasure is refused. A recovery applies the notices like records | E19: without the notice the person returns, with it they stay erased |
| Erased data cannot silently reappear | as above, plus the unchanged rule that an export is loaded only after scrubbing with a complete ledger | E14, E16, E19 |

**Limitation of the last two rows.** No system we have can prove them cryptographically during an outage: the only
place outside the database and the backup store is email. The guarantee is therefore procedural. It holds if (a) the
notice really arrives in the team mailbox and is kept, and (b) the person doing a recovery searches the mailbox and
gives the notices to the tool. The system knows only that the provider accepted the message. If email is down too,
the erasure waits. Safest operation: use the emergency path only when a request cannot wait; confirm the notice
arrived; keep it until the portal shows the record as stored. A stronger guarantee needs a second independent store
(new infrastructure, not proposed now).

### 2.3 Email fails closed (decision 3)
`emailSetup`: five settings trimmed and checked strictly, each unusable one named. Missing or invalid: the email
process is a FAILED run (`email_not_configured` / `email_config_invalid`); the queue is untouched (no attempt used,
nothing given up) and is sent once corrected. A run with a failed send is a failed run (`email_send_failed`); the row
keeps the provider's code and its bounded retries. Unchanged: one queue row per application and kind, idempotency key
per row, 8 attempts, 3-day limit once sending works, an application never depends on email. New read-only operator
report `email_events`: the provider's last event per accepted message.

### 2.4 Staff screens (decision 4)
`src/index.css` does not exist in this project and was never in its history; the stylesheet is `src/styles.css`, last
changed 4 Nov 2026. No stylesheet, colour, font or layout token was changed. Where that report came from is NV.
Frontend changes of the whole remediation, all inside the Applications module:

| File | Change |
| --- | --- |
| `src/lib/careers/recruiter-data.ts` | erase answers complete / pending; new read `erasureRecords`; two messages |
| `src/components/careers/recruiter/ErasureRecords.tsx` (new) | Admin-only note on an erased application and on the Applications page, shown with the existing note style |
| `ApplicationDetail.tsx`, `ApplicationsDashboard.tsx` | one line each to place the notes; wording of the outage option |
| `fixtures.ts` | the fictional preview implements the same two calls |

They take effect only when the site is next published; until the backend is deployed the note on an erased
application would say "could not be checked". Publishing the site is not part of this package.

## 3. Local validation (L)

| Suite | Result |
| --- | --- |
| Backend, application path | 49 of 49 |
| Backend, Package 5 incl. E17, new E18 (email) and E19 (outage, recovery after database loss) | 18 of 18 in 2 of 3 complete runs; in 1 run E13 reported 7 instead of 10 snapshots under load (0 inconsistent snapshots; a speed threshold of an unchanged test, not relaxed) |
| Staff screens | 22 passed |
| Complete acceptance sequence, unchanged | 31 passed, 0 failed, 3 NE (S06, K01, R01) |
| Targeted acceptance | 19 passed, 0 failed, 0 NE |
| Recovery drill, directory as store | 21 of 21; stops without complete records; stops without the notice statement |
| Deployment script against the stand-in | 28 of 28 (53 loaded files of 4 functions) |
| Operator commands against a stand-in endpoint | records, events, start, loop, stop: as expected; secret file removed |
| Site unit tests, build | 57 passed; build OK |

NV: everything hosted; Cloud Shell specifics (apt-get, npx bun, tmux, gcloud); whether the Resend key may read
message events; whether the team mailbox receives mail; the emergency path on hosted (it cannot be exercised there
without breaking the backup settings: local evidence only).

## 4. Acceptance position (decision 5)

| Check | Position |
| --- | --- |
| S04, S05, S06, R01 | local-only evidence (P12; P03, P04; P05 to P09; E05). Not hosted passes |
| A03 (antivirus file through the public form) | stays NE. Hosted detection and rejection: T04, server-side |
| K01 | T05, T06, T10 |
| M01 | Hosted evidence (O): on 22 Dec 03:28 UTC the scanner trigger started all four processes and each succeeded (`limits_purge` 03:28:16, `retention_check` 03:28:17, `upload_cleanup` 4 runs to 16:52, `email_retry` 12 runs to 17:22). Not inside the window, hence FAIL in run 2. With the new code: T11, as named tasks in the operator loop; no waiting for a schedule |
| M02 | Three separate facts. Provider acceptance: O for 4 emails on 22 Dec 17:22 (one attempt, provider id); T12 repeats it. Provider delivery event: `gcp-operator.sh events` (NV). Inbox receipt: only Elias can state it for the team notification; the candidate address is the provider's test recipient |
| New | T14 Admin view of erasure records; drill R05 |

## 5. Package

`careers-package-6-remediation-final.zip`; SHA-256 `3d52a2b5edb2d9b2e53dcf3edcfd4f9d14151f6a5ed0690fd494609c6249518b` (122 files, with `SHA256SUMS.txt` inside).
Supersedes `careers-package-6-remediation.zip` (d5b61bd8…), which must not be deployed.

Changed since the deployed Package 5 (functions): `_shared/careers/backup.ts`, `email.ts`, `erasure.ts`,
`housekeeping.ts`, `maintenance.ts`, `runtime.ts`, `s3.ts`, `staff.ts`, new `notice.ts`,
`careers-housekeeping/index.ts`, `careers-staff/index.ts`. Unchanged: `careers-apply`, `careers-scanner/index.ts`
(both are redeployed with the shared modules they load), database, scanner container, Scheduler.
Tools: `deploy/careers-applications/gcp-operator.sh`, `recovery-drill.sh`, `acceptance/acceptance-targeted.ts`,
`acceptance/acceptance-targeted-open.sql`, `scripts/careers/backup-tool.ts`.

**Rollback of the functions:** run `supabase-deploy-package5.ps1` from the folder of the package deployed on 22 Dec
(`careers-package-5-verify-rev2`); it redeploys and verifies that source. Do NOT use `-Rollback`: it returns to the
state before Package 5. No data change needs undoing; records written by `records` are valid for both versions.
**Interruption of the targeted run:** `acceptance-emergency-stop.sql` first, then `acceptance-recover.sql`,
`acceptance.ts cleanup`, `acceptance-teardown.sql`.

## 6. Execution sequence (one deployment, one window)

| # | Who | Command | Expected |
| --- | --- | --- | --- |
| 1 | Elias, Cloud Shell | unzip; `bash deploy/careers-applications/gcp-operator.sh scheduler` | `PRODUCTION SCHEDULER … PAUSED`, `TEMPORARY JOBS: none` |
| 2 | Elias, Windows | `.\deploy\careers-applications\supabase-deploy-package5.ps1` from the new folder | `all 53 required files of 4 functions`, `Deployed and verified` |
| 3 | Elias, Cloud Shell | `bash deploy/careers-applications/gcp-operator.sh records` | `"ok":true`, `"written":10`, `"pending":0`, HTTP 200 |
| 4 | Elias, Cloud Shell | `bash deploy/careers-applications/gcp-operator.sh drill` | `RECOVERY DRILL PASSED: 21 of 21` |
| 5 | Lovable | `baseline`, `prepare`, `acceptance-targeted-open.sql` | window open, fictional only |
| 6 | Elias, Cloud Shell | `bash deploy/careers-applications/gcp-operator.sh start` | `BACKUP: configured and working`, `STARTED` |
| 7 | Lovable | `run`; sends three document ids at T07 | |
| 8 | Elias, Cloud Shell | `bash deploy/careers-applications/gcp-operator.sh restore <Z> <X> <Y>` | restored, refused, refused |
| 9 | Lovable | rest of the run, `acceptance-teardown.sql`, `finish`, report | |
| 10 | Elias, Cloud Shell | `bash deploy/careers-applications/gcp-operator.sh events`, then `… stop` | events; `TEMPORARY SECRET FILE: removed`; `PAUSED` |

Steps 2 to 10 change the hosted project and need Elias's authorization. Steps 1, 3, 4, 6, 8, 10 ask once each for
`CAREERS_CRON_SECRET` (hidden; kept only in one memory file, removed by `stop`). Step 4 asks for the five backup values.

## 7. Cost
No new service, plan or billing activation. Email notices: one message per emergency erasure. The targeted run adds a
few small objects to R2, about 120 scanner starts and about 400 operator calls; expected inside the existing
allowances (NV against an invoice).

## 8. Risks, blockers, decisions

1. **Team mailbox (decision).** The emergency erasure relies on `CAREERS_TEAM_EMAIL` being a mailbox that receives
   and keeps mail. Earlier records call `careers@sync-talent.io` planned, not operational. If it does not receive
   mail yet, the emergency option must not be used until it does.
2. **Authorization** for steps 2 to 10.
3. The procedural limit in 2.2.
4. E13 is sensitive to machine load (section 3).
5. `email_events` may answer `not_permitted` with a sending-only provider key; sending is unaffected.
6. Function fingerprint not re-run since 22 Dec 03:40 UTC (no schema migration since).
7. Supabase Free plan decision before launch (cost register, unchanged). No production launch is prepared here.
