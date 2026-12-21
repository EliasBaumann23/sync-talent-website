# Package 6 acceptance run: LOCAL SIMULATION

Started 2026-12-21T23:42:10.927Z, finished 2026-12-21T23:42:41.935Z. Fictional data only.

**31 passed, 0 failed, 3 not executed.** Local simulation: sign-in, storage, Google identity, bot check, email and backup are stand-ins; hosted behaviour is NOT verified by this report.

| Check | Result | What | Note |
| --- | --- | --- | --- |
| P01 | PASS | three temporary sign-in identities created (no email is sent to them; they are deleted by "finish") |  |
| V01 | PASS | the fictional vacancy is active and not public: list, direct request, staff-only table, sitemap | sitemap and public pages: NOT part of the local simulation |
| V02 | PASS | applications to it are closed for a visitor, an Editor and a person without a role; open for an Admin only |  |
| V03 | PASS | bot check: an Admin without a valid verification result gets no upload address | bot check is a stand-in locally |
| V05 | PASS | acceptance window: only fictional applications are possible (no real native vacancy active, none can be activated: checked by the setup script) |  |
| V04 | PASS | no real vacancy accepts applications under the fictional notice |  |
| A01 | PASS | browser: clean CV, with consent for future opportunities submitted through the form; stored once, in quarantine only, with the uploaded bytes | verification widget is a stand-in locally (APP-2026-8D63254B65) |
| A02 | PASS | browser: CV with active content (JavaScript) submitted through the form; stored once, in quarantine only, with the uploaded bytes | verification widget is a stand-in locally (APP-2026-3E3DB229E5) |
| A03 | PASS | browser: CV carrying the harmless antivirus test string submitted through the form; stored once, in quarantine only, with the uploaded bytes | verification widget is a stand-in locally (APP-2026-DE151D168E) |
| A04 | PASS | consents recorded with the notice version; two emails queued per application; nothing public changed |  |
| G01 | PASS | acceptance window after the submissions: still fictional-only; every queued email belongs to a fictional application |  |
| S01 | PASS | clean CV: both checks passed for the same file, released to the staff bucket byte for byte, quarantine copy removed | attempts 1 |
| S02 | PASS | active content: rejected by the inspection, never released, kept away from staff; the application itself is not rejected |  |
| S03 | PASS | antivirus test string: reported infected by the engine, never released |  |
| S04 | PASS | interrupted release: a recorded pair of results without the release step is completed by the next scanner contact |  |
| S05 | PASS | abandoned lease: a document locked by a worker that never answers is not touched while locked; afterwards one failed attempt is counted, it is retried after its waiting time, and completes | waiting time ended by hand in the local simulation |
| S06 | NOT EXECUTED | late result after lease expiry is refused; a result needs the ticket of its current lease | needs the scanner's own Google identity, which this script cannot and must not hold. Executed locally: backend suite P05-P09 (real database). |
| D01 | PASS | CV download: Admin and Editor each get the file byte for byte, once per authorization; both steps are in the history |  |
| D02 | PASS | CV download refused: visitor, person without a role, another staff member's authorization, wrong token, quarantined document; no storage address is handed out |  |
| C01 | PASS | concurrency: ten simultaneous uses of one authorization deliver the file exactly once |  |
| C02 | PASS | concurrency: two staff members change the same status at the same moment; one change is stored, nothing is overwritten |  |
| W01 | PASS | withdrawal of the future-opportunities consent: recorded by an Admin with their own session; refused for an Editor |  |
| E01 | PASS | erasure: refused for an Editor; by an Admin the file leaves storage first, then the application is anonymized; a download authorized earlier is useless |  |
| E02 | PASS | concurrency: two erasures of one application at the same moment end in one consistent anonymized record |  |
| M01 | PASS | scheduled maintenance ran from the scanner trigger and recorded each process | succeeded: email_retry, upload_cleanup, limits_purge, retention_check, cv_backup, backup_verify |
| M02 | PASS | email: the confirmation and the team notification of an application were sent once each | mail provider is a stand-in locally; real delivery NOT verified |
| K01 | NOT EXECUTED | backup: an encrypted copy of a released CV exists and the copy of an erased CV is gone | no copy yet: the daily backup of this window ran before a CV was released, or the backup store is not configured. Check again after the next daily run |
| R01 | NOT EXECUTED | retention expiry erases an application when its date is reached | needs months to pass; the date cannot be set by hand (database rule). Executed locally with a controlled clock: backend suite E05. |
| Z01 | PASS | all fictional applications erased through the real erasure path; both buckets hold no file of this run |  |
| Z02 | PASS | operational figures: the application counters shown to staff do not include any fictional record |  |
| G02 | PASS | acceptance window at the end of the run: still fictional-only |  |
| F01 | PASS | native applications are switched off again; no active native vacancy; the fictional vacancy is archived and was never public |  |
| F02 | PASS | temporary identities deleted; the staff register is as before the run |  |
| F03 | PASS | integrity: public vacancies, real records, buckets and stored files equal the state before the run | retained permanently: 1 archived fictional vacancy, 5 anonymized fictional applications, 12 ledger entries, 2 fictional notice records |
