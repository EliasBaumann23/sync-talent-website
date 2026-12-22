# Package 6 targeted acceptance run: HOSTED

Started 2026-12-22T19:19:09.438Z, finished 2026-12-22T19:26:21.852Z. Fictional data only.

**19 passed, 0 failed, 0 not executed.**

| Check | Result | What | Note |
| --- | --- | --- | --- |
| B10 | PASS | state before the targeted run: applications off, no fictional vacancy open, no un-erased fictional application, buckets private and empty |  |
| P10 | PASS | one temporary Admin sign-in identity created (no email is sent to it; it is deleted by "finish") |  |
| T01 | PASS | window: applications on for the fictional vacancy only; it is active and not public; no real native vacancy is active; the temporary Admin can sign in |  |
| T02 | PASS | server-side intake with the backend key (no form, no bot check, no workstation): two clean CVs and the antivirus test document, each stored once in quarantine with its exact bytes | X APP-2026-58E35587D4, Y APP-2026-1C6F344E8A, Z APP-2026-69F89C992D |
| T03 | PASS | clean CVs: both checks passed, released to the staff bucket byte for byte, quarantine copy removed |  |
| T04 | PASS | antivirus (hosted counterpart of S03): the document carrying the harmless antivirus test string is reported infected by the engine, never released, never in the staff bucket, and no download is authorized | engine: ClamAV/1.5.5/28219; inspection: rejected |
| T05 | PASS | encrypted backup: each released CV has a copy recorded by a successful backup run; the infected document has none |  |
| T06 | PASS | erasure removes the backup copy: an Admin erases X; the file leaves storage, the copy is removed at once, the application is anonymized |  |
| T07 | PASS | recovery of a lost file: the stored CV of Z is removed (simulated loss) and comes back from its encrypted copy, byte for byte | answers shown to the owner in Cloud Shell (expected: restored, refused, refused) |
| T08 | PASS | a restore never brings back erased or unreleased data: after the restore requests X is in neither bucket and Y is not in the staff bucket |  |
| T09 | PASS | export and erasure records: after the erasure a backup run succeeded (new export) and the backup check succeeded (export opens and is consistent, every erasure has its record in the store, copies and records agree) |  |
| T14 | PASS | erasure records, as the Admin sees them: the backup store answers and no erasure is waiting for its record | 12 erasures in the ledger, each with its record in the store |
| T12 | PASS | email (M02), first of three separate facts: the confirmation and the team notification of an application are each ACCEPTED BY THE PROVIDER once (queue row sent, one attempt, provider message id stored) | provider acceptance: verified here. Provider delivery event: read by the owner with "gcp-operator.sh events" (the provider key is not available to this script). Inbox receipt: not verifiable by any system; the owner states whether the team notification arrived. The candidate address is the provider's test recipient and has no inbox |
| T10 | PASS | all fictional applications erased through the real erasure path; the last backup copy is removed; neither bucket holds a file of this run |  |
| T11 | PASS | maintenance (M01): each of the four processes completed successfully during this window, as the named task of the operator endpoint or from the scanner trigger (the register does not record which) | last successful run BEFORE this window (trigger-started, when no operator loop was running): limits_purge 2026-12-22T03:28:16.993248+00:00; retention_check 2026-12-22T03:28:17.441473+00:00 |
| T13 | PASS | end of the run: no un-erased fictional application, no stored file, the fictional vacancy closed, the temporary Admin deactivated, no real record touched |  |
| F10 | PASS | applications are switched off; no active native vacancy; every fictional vacancy is archived and none was ever public |  |
| F11 | PASS | temporary identity deleted; the staff register is as before the run |  |
| F12 | PASS | integrity: public vacancies, real records, buckets and stored files equal the state before the run | retained permanently: 1 archived fictional vacancy, 3 anonymized fictional applications, 6 ledger entries |
