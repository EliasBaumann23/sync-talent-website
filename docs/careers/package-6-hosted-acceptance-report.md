# Package 6 acceptance run: HOSTED

Started 2026-12-22T04:41:42.679Z, finished 2026-12-22T17:27:31.068Z. Fictional data only.

**29 passed, 1 failed, 8 not executed.**

| Check | Result | What | Note |
| --- | --- | --- | --- |
| P01 | PASS | three temporary sign-in identities created (no email is sent to them; they are deleted by "finish") |  |
| P02 | PASS | continuation: baseline and earlier results restored from the checkpoint; the three temporary identities got new passwords |  |
| V01 | PASS | the fictional vacancy is active and not public: list, direct request, staff-only table, sitemap |  |
| V02 | PASS | applications to it are closed for a visitor, an Editor and a person without a role; open for an Admin only |  |
| V03 | PASS | bot check: an Admin without a valid verification result gets no upload address |  |
| V05 | PASS | acceptance window: only fictional applications are possible (no real native vacancy active, none can be activated: checked by the setup script) |  |
| V04 | PASS | no real vacancy accepts applications under the fictional notice |  |
| A01 | PASS | browser: clean CV, with consent for future opportunities submitted through the form; stored once, in quarantine only, with the uploaded bytes | APP-2026-F5C22307B4: submitted by hand |
| A02 | PASS | browser: CV with active content (JavaScript) submitted through the form; stored once, in quarantine only, with the uploaded bytes | APP-2026-E1F58AE729: submitted by hand |
| A03 | NOT EXECUTED | browser: CV carrying the harmless antivirus test string submitted through the form; stored once, in quarantine only, with the uploaded bytes | antivirus-test.pdf was not submitted by hand within the waiting time |
| A04 | PASS | consents recorded with the notice version; two emails queued per application; nothing public changed |  |
| G01 | PASS | acceptance window after the submissions: still fictional-only; every queued email belongs to a fictional application |  |
| S01 | PASS | clean CV: both checks passed for the same file, released to the staff bucket byte for byte, quarantine copy removed | attempts 1 |
| S02 | PASS | active content: rejected by the inspection, never released, kept away from staff; the application itself is not rejected |  |
| S03 | NOT EXECUTED | antivirus test string: reported infected by the engine, never released | application C was not submitted |
| S04 | NOT EXECUTED | interrupted release: a recorded pair of results without the release step is completed by the next scanner contact | the scanner reached the document before the test could record the pair (hosted timing); covered locally by P12 |
| S05 | NOT EXECUTED | abandoned lease: a document locked by a worker that never answers is not touched while locked; afterwards one failed attempt is counted, it is retried after its waiting time, and completes | the scanner reached the document before the test could lock it (hosted timing); covered locally by P03/P04 |
| S06 | NOT EXECUTED | late result after lease expiry is refused; a result needs the ticket of its current lease | needs the scanner's own Google identity, which this script cannot and must not hold. Executed locally: backend suite P05-P09 (real database). |
| D01 | PASS | CV download: Admin and Editor each get the file byte for byte, once per authorization; both steps are in the history |  |
| D02 | PASS | CV download refused: visitor, person without a role, another staff member's authorization, wrong token, quarantined document; no storage address is handed out |  |
| C01 | PASS | concurrency: ten simultaneous uses of one authorization deliver the file exactly once |  |
| C02 | PASS | concurrency: two staff members change the same status at the same moment; one change is stored, nothing is overwritten |  |
| W01 | PASS | withdrawal of the future-opportunities consent: recorded by an Admin with their own session; refused for an Editor |  |
| E01 | PASS | erasure: refused for an Editor; by an Admin the file leaves storage first, then the application is anonymized; a download authorized earlier is useless |  |
| E02 | PASS | concurrency: two erasures of one application at the same moment end in one consistent anonymized record |  |
| M01 | FAIL | scheduled maintenance ran from the scanner trigger and recorded each process | no successful run of limits_purge (runs: 14) |
| M02 | NOT EXECUTED | email: the confirmation and the team notification of an application were sent once each | email is not configured in this project: both emails stay queued and the application is unaffected |
| K01 | NOT EXECUTED | backup: an encrypted copy of a released CV exists and the copy of an erased CV is gone | no copy yet: the daily backup of this window ran before a CV was released, or the backup store is not configured. Check again after the next daily run |
| R01 | NOT EXECUTED | retention expiry erases an application when its date is reached | needs months to pass; the date cannot be set by hand (database rule). Executed locally with a controlled clock: backend suite E05. |
| Z01 | PASS | all fictional applications erased through the real erasure path; both buckets hold no file of this run |  |
| Z02 | PASS | operational figures: the application counters shown to staff do not include any fictional record |  |
| G02 | PASS | acceptance window at the end of the run: still fictional-only |  |
| X01 | PASS | contained: native applications off, no fictional vacancy open, no temporary staff member active, no real native vacancy active |  |
| X02 | PASS | contained: nothing can be submitted, by a visitor or with the temporary Admin session; no upload address is issued |  |
| X03 | PASS | contained: the real records are as before the run |  |
| F01 | PASS | native applications are switched off again; no active native vacancy; the fictional vacancy is archived and was never public |  |
| F02 | PASS | temporary identities deleted; the staff register is as before the run |  |
| F03 | PASS | integrity: public vacancies, real records, buckets and stored files equal the state before the run | retained permanently: 1 archived fictional vacancy, 4 anonymized fictional applications, 10 ledger entries, 2 fictional notice records |

## Findings and limits of this run (22 Dec 2026, UTC)

Status words: O = observed on the hosted project, NV = not verified, NE = not executed.

### Final state after teardown and `finish` (O, read at 17:30 UTC)

| Item | State |
| --- | --- |
| Native applications | off (`SELECT false`) |
| Fictional vacancy `acceptance-test-run-1` | archived, never public |
| Active native vacancies | 0 |
| Accounts / staff | 1 account, 1 active Admin (Elias); the three temporary identities are deleted |
| Applications | 4, all anonymized (fictional, retained as anonymized records with their history) |
| Documents not deleted / stored files | 0 / 0 |
| Erasure ledger | 10 entries |
| Upload attempts | 4 consumed attempt records remain until the hourly clean-up removes them |
| F01, F02, F03 | passed |

### M01 failed: cause is the check's time window, not a missing process

M01 requires a successful run of `email_retry`, `upload_cleanup`, `limits_purge` and `retention_check` after the
baseline of 04:41 UTC. `limits_purge` and `retention_check` run every 23 hours and both succeeded at 03:28 UTC, started
by the scanner trigger, 73 minutes before the baseline; they were not due again during the window. `email_retry` and
`upload_cleanup` ran and succeeded inside the window. The result stays FAIL as recorded. Both daily processes are due
again after 02:28 UTC on 23 Dec; they run only if a scanner trigger arrives, and the production Scheduler is paused.

### K01 not executed, and the earlier "backup gate passed" statement is withdrawn

Nine `cv_backup` runs between 16:55 and 17:27 UTC all recorded `succeeded`, 0 processed, 0 failed, in 0.11 to 0.27
seconds each. Three released fictional CVs existed from 17:08 to 17:19 UTC and none was copied (`backed_up_at` empty on
all four documents). `backupDue` returns "succeeded, 0 processed" without contacting the store when the backup store is
not configured (`configured: false`), and a run that really writes the daily export cannot finish in 0.13 seconds; the
failed run of 03:28 UTC, which did contact the store, took 0.44 seconds. The 04:23 UTC run took 0.11 seconds as well.

Conclusion: the hosted functions most probably treat the backup store as not configured since the R2 secrets were
re-entered. This is an inference from timing and results: NV. The run register does not store the `configured` value;
the response of each manual run does, and it is on screen in the Cloud Shell `backup` session.

Consequences if confirmed: no CV backup, no daily export and no erasure record in the backup store exist for this run;
the statement of 04:23 UTC that the corrected R2 credentials were confirmed was wrong (the register value "succeeded"
does not distinguish a working store from an unconfigured one). A store counts as configured only if the endpoint is
`https://` plus lower-case host with no path and no trailing space, the bucket name is lower-case, the key ID has at
least 16 and the secret at least 32 characters, and `CAREERS_BACKUP_KEY` has at least 43 characters.

### Email (M02)

M02 was reported NOT EXECUTED at the moment of the check. Afterwards (17:22 UTC) the register shows 4 emails sent
(2 confirmations, 2 team notifications, one attempt each) and 4 given up without an attempt (the two applications
erased first). Delivery to the `resend.dev` test addresses is NV.

### Not executed on hosted

A03, S03 (file 5 was blocked by the owner's antivirus and was not submitted; nothing was bypassed), S04, S05 (hosted
timing; covered locally by P12, P03/P04), S06, R01 (by design; covered locally by P05-P09 and E05), M02, K01 (above).

### Open before any launch decision

1. Backup store: confirm `configured`, correct the stored values, then repeat K01 and the erasure-record check.
2. M01: repeat once the two daily processes have run inside a window, or accept the 03:28 UTC evidence.
3. A03/S03: the antivirus verdict on the hosted scanner is NE.
