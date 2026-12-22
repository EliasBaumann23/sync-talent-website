# Package 6: checkpoint of 22 Dec 2026, 06:05 UTC, and continuation

Status values: **O** observed from the sandbox, **R** reported by Elias, **NE** not executed, **NV** not verified.

Package 6 is paused. The hosted acceptance window is **closed** and was not reopened after the stop. No deployment and no
migration was repeated. No production launch is authorized. The production Scheduler stays paused (R).

## 1. Hosted state at the pause (read-only, 05:53 to 06:02 UTC)

| Item | Result | Status |
| --- | --- | --- |
| Native applications | switched off (function text `SELECT false`); the form answers "not accepting" | O |
| Fictional vacancy `acceptance-test-run-1` | `closed`, never public; 0 active native vacancies; 1 real vacancy, unchanged | O |
| Temporary staff | Admin and Editor registrations exist, both **inactive**; the only active staff member is Elias (Admin) | O |
| Temporary sign-in identities | 3 exist (`atlas-acceptance-admin/-editor/-outsider@example.invalid`), 4 accounts in total. They hold no permission while inactive; the deactivated temporary Admin is refused as staff (401). They are deleted by the last step of the run | O |
| Fictional applications, candidates, documents, upload attempts | 0, 0, 0, 0 (none was ever submitted) | O |
| Stored files | 0; both buckets private | O |
| `acceptance.ts contained` | X01, X02, X03 passed (repeated at 06:00 UTC) | O |
| Maintenance runs since 04:00 UTC | none failed; last trigger 05:38 UTC (pump stopped after run 61) | O |
| Backup store | `cv_backup` succeeded at 04:23:33 UTC with 0 failures | O |
| Production Scheduler paused; temporary pump job state | as reported; not readable from the sandbox | R / NV |

## 2. Acceptance results so far (hosted)

Preserved in `docs/careers/package-6-hosted-attempt-1-results.json` (first attempt) and
`docs/careers/package-6-hosted-checkpoint.json` (results, baseline, identity IDs; no password, key or session).

| Group | Checks | Result |
| --- | --- | --- |
| Baseline, preparation | B01, P01 | passed |
| Vacancy isolation, Admin-only access, bot check refuses a missing verification, window fictional-only | V01 to V05 | passed |
| Window intact during and at the end of the run | G01, G02 | passed |
| End-of-run state | Z01, Z02 | passed |
| Containment after the stop | X01, X02, X03 | passed |
| Form submissions by the automated browser | A01, A02, A03, S04, S05 | **failed**: Cloudflare's bot check gives no verification to an automated browser (confirmed in headless and headed mode). Not a defect of the application path |
| Maintenance | M01 | **failed**: no successful `upload_cleanup` run had happened yet inside the window (timing); `upload_cleanup` has since succeeded |
| Everything that needs an application: consents, scan verdicts, download, withdrawal, erasure, backup of a CV, email | A04, S01 to S03, D01, D02, C01, C02, W01, E01, E02, M02, K01 | NE |
| Scanner's own identity; retention expiry | S06, R01 | NE by design on hosted (covered by the Cloud Run qualification and the local simulation) |

Totals: 14 passed, 6 failed (one cause each, see above), 15 not executed. **Backup of an empty project: succeeded.
Erasure on hosted: NE.**

## 3. What was prepared tonight (nothing of it executed on hosted)

| Item | Purpose | Local test |
| --- | --- | --- |
| `acceptance-reopen.sql` | reopens the same contained run: reactivates the temporary Admin and Editor, switches native applications on, sets the fictional vacancy active; refuses if anything is not exactly as expected or if any fictional application exists | see section 6 |
| `ACCEPTANCE_BY_HAND=1 bun acceptance.ts run` | the run takes over each hand-submitted application by the checksum of its file | see section 6 |
| `bun acceptance.ts resume` | only if the sandbox work folder was lost overnight: restores baseline and earlier results from the checkpoint, gives the three temporary identities new passwords; refuses unless contained and without applications | see section 6 |
| `restore_fixtures.sh` | rebuilds the fixture folder from the two archives below (the generator does not reproduce the same bytes) | run, checksums equal |
| Five fictional documents | `acceptance-fictional-cvs-1-to-4.zip` (SHA-256 `c75fbbb5…03fd`), `acceptance-fictional-cv-5-antivirus-test.zip` (SHA-256 `ae743b96…b9ff`) in Files, collection "Candidate applications review" | checksums equal the fixtures |

## 4. Continuation: exact steps

Authorization needed first: `acceptance-reopen.sql` and `acceptance.ts resume` are new since the approved Package 6
archive. They run only after Elias says so.

| # | Who | Step |
| --- | --- | --- |
| 1 | Elias | Cloud Shell: `tmux new -s pump 'bash gcp-acceptance-pump.sh 100 45; bash'` (if it says the session exists: `tmux kill-session -t pump` first). Write "pump started" |
| 2 | Lovable | Read-only: containment state as in section 1, fingerprint, a pump trigger has reached the backend. Stop if anything differs |
| 3 | Lovable | `bash restore_fixtures.sh`. If the state file is gone: `ACCEPTANCE_CHECKPOINT=docs/careers/package-6-hosted-checkpoint.json bun acceptance.ts resume` |
| 4 | Lovable | `acceptance-reopen.sql` (the window opens), then `ACCEPTANCE_BY_HAND=1 bun acceptance.ts run`. V01 to V05 are repeated because they prove the reopened window; nothing else is repeated |
| 5 | Elias | When told "window open": the five submissions of section 5, within 40 minutes, about 5 minutes of work |
| 6 | Lovable | The run continues by itself: scan verdicts, logged download, withdrawal, erasure of all five, backup, emails, window checks. About 30 to 60 minutes, depending on the scanner triggers |
| 7 | Lovable | `acceptance-teardown.sql` (switch off, vacancy archived, temporary registrations removed), `bun acceptance.ts finish` (temporary identities deleted, integrity comparison with the baseline of 04:41 UTC), final report |
| 8 | Elias | When told: stop the pump (`tmux kill-session -t pump`); the pump removes its temporary job when it ends on its own |

On any failure: `acceptance-emergency-stop.sql` first, then `acceptance-recover.sql`, `acceptance.ts cleanup`,
`acceptance-teardown.sql`, `acceptance.ts finish`, then the report.

Timing of the backup check (K01): the hosted CV backup runs every 23 hours; the last one ran at 04:23:33 UTC on
22 Dec, so the next is due at the first scanner trigger after **03:23 UTC on 23 Dec (21:23 on 22 Dec, Mexico City)**.
K01 needs a released fictional CV to exist when that backup runs. A run earlier in the day reports K01 NOT EXECUTED;
the erasure checks (E01, E02, Z01) are not affected, and each erasure still writes its record to the backup store
first. How long the run would have to hold a CV for K01 is NOT VERIFIED and is checked before the window opens.

Expected to stay NOT EXECUTED on hosted in by-hand mode: S04 and S05 when the scanner reaches the document before the
test can intervene (both covered locally), S06 and R01 (by design).

## 5. The five submissions by hand

1. Download both archives from Files and unpack them. If Windows Defender removes `5-fictional-cv-antivirus-test.pdf`
   (it carries the harmless standard antivirus test string), skip the fifth submission; its three checks are then
   reported NOT EXECUTED.
2. Sign in at `https://sync-talent.io/admin/login` with your own Admin account.
3. Open `https://sync-talent.io/admin/acceptance/acceptance-test-run-1`. The page must show notice version
   `ACCEPTANCE-TEST-1`.
4. Submit the form five times, in this order, reloading the page between submissions:

| # | File | Email | Future-opportunities consent |
| --- | --- | --- | --- |
| 1 | `1-fictional-cv.pdf` | `delivered+atlas-1@resend.dev` | **tick** |
| 2 | `2-fictional-cv.pdf` | `delivered+atlas-2@resend.dev` | leave empty |
| 3 | `3-fictional-cv.pdf` | `delivered+atlas-3@resend.dev` | leave empty |
| 4 | `4-fictional-cv.pdf` | `delivered+atlas-4@resend.dev` | leave empty |
| 5 | `5-fictional-cv-antivirus-test.pdf` | `delivered+atlas-5@resend.dev` | leave empty |

   Every time: first name `Fictional`, last name `Test`, phone `+52 55 0000 0000`, location `Mexico City`, position
   `Acceptance test`, LinkedIn and comments empty, tick "I have read the Privacy Notice", wait for the security check,
   then "Submit application".
5. Rules: fictional data only; the email must end in `@resend.dev` (the mail provider's test address, the run refuses
   anything else); do not change or rename the files' content; do not retry a failed submission (6 attempts per
   10 minutes are allowed, a failed one counts). Report a failure instead.

## 6. Local validation of the continuation

Run on the local simulation (real database with Migrations A to F, real scanner worker with ClamAV, real browser on
the form; sign-in, storage, Google identity, bot check, email and backup are stand-ins). Hosted behaviour is NOT
verified by these runs.

| Scenario | Result |
| --- | --- |
| `byhand:resume`: run contained before any application, state file deleted, `resume`, `acceptance-reopen.sql`, five submissions through the form, run, teardown, finish | PASSED: 34 passed, 0 failed, 4 not executed (S04, S05, S06, R01); reopen refused while the window is open and after the run; resume refused while the state file exists; final state closed, 0 files |
| `byhand:noc`: the same without the state loss and without the fifth (antivirus test) document | PASSED: 31 passed, 0 failed, 6 not executed (A03, S03, S04, S05, S06, R01) |
| Unchanged automated sequence (regression) | 31 passed, 0 failed, 3 not executed (S06, K01, R01); K01: the simulated daily backup ran before a CV was released (timing) |

Not verified: the real bot check accepting Elias's browser on the acceptance page; a hand submission against the
hosted functions; the temporary password renewal against the hosted sign-in service (the same call is used by the
approved `cleanup` step, tested locally only).

## 7. Resumption on 22 Dec 2026, 16:33 to 16:40 UTC (before the window is reopened)

Elias authorized the controlled reopening (`acceptance-reopen.sql`, `acceptance.ts resume`), to be executed only after
he confirms that the pump runs.

| Item | Result | Status |
| --- | --- | --- |
| Hosted state | applications off; `acceptance-test-run-1` closed; staff `admin:true, admin:false, editor:false`; 4 accounts (3 temporary); 0 applications, candidates, documents, upload attempts, erasures, stored files; buckets private; no failed maintenance run since 04:00 UTC | O |
| `restore_fixtures.sh` | 5 files, checksums equal the handed-out documents | O |
| `acceptance.ts resume` | P02 passed: baseline and earlier results restored, the three temporary identities got new passwords (they hold no permission) | O (hosted) |
| `acceptance.ts contained` | X01, X02, X03 passed | O (hosted) |
| Function fingerprint | not re-run today; no migration since the last comparison | NV |

### One-time CV backup during the run (K01)

An existing mechanism is used; nothing is changed, bypassed or re-dated. The deployed operator endpoint
`careers-housekeeping` ("manual runs, acceptance tests and recovery") runs one named maintenance process when the
request carries `CAREERS_CRON_SECRET`: task `cv_backup` executes the same `backupDue` under the same lock and run
register as the daily run. Only Elias holds the secret, so the request is sent from Cloud Shell (hidden input, kept
in memory-backed storage, removed when the loop ends). It is repeated every 4 minutes for 2 hours, so that one run
falls after a fictional CV is released and a last one after all erasures; the export of the day is stored under one
name per day and is overwritten, so the last one holds the post-erasure state.

- Effect on the schedule: none on the rule (23 hours after the last success). The next daily run therefore falls
  about 23 hours after the last manual run instead of at 03:23 UTC on 23 Dec.
- Run side: `ACCEPTANCE_BACKUP_WAIT_MIN` (new, default 0) lets K01 wait a bounded time for the copy. Not exercised on
  the local simulation (three added lines; type-checked only).
- If the secret is not at hand: K01 stays NOT EXECUTED today. `CAREERS_CRON_SECRET` is used by this endpoint only, so
  Elias may replace it with a new random value of 32+ characters in the Supabase secrets (no deployment) and use that.
- Not verified before the run: the endpoint accepting the secret (requirement T3). The Cloud Shell command checks it
  first, on the closed and empty project, and prints ACCEPTED or REFUSED.
