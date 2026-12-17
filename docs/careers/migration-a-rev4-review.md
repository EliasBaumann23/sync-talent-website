# Migration A revision 4 — change summary and test results

17 Dec 2026. Responds to Elias's independent static review of revision 3. **Not executed on hosted Supabase.** All results below come from the isolated hosted-like test database (PostgreSQL 17.12, migrations run as a non-superuser, hosted default privileges present), with fictional data only. SQL: `docs/careers/proposed-applications-migration-a.sql` (752 lines).

## 1. Change summary

| Review point | Correction in revision 4 |
| --- | --- |
| 1. Dual security checks | Inspection and malware scan have separate status, check name and date. Release requires inspection passed **and** scan clean. The staff bucket and the release date can only be set together. The document guard now also runs on insert and refuses anything but quarantine with both checks pending. Each result is final and dated by the database. No provider is named. |
| 2. Download grants | When a grant is used, the database re-checks: same signed-in staff member, still active, document still passed both checks, released and undeleted, not expired, not used. Only the staff member's own session can use a grant; the backend key cannot. A simultaneous second use waits and is then refused. |
| 3. Backend privileges | The blanket grant is replaced by explicit rights per table (listed in test 40). No TRUNCATE, REFERENCES or TRIGGER on any table. No write on the activity history, on existing consents, notices or the erasure ledger. No DELETE on candidates, applications, documents, emails or grants. Append-only tables also refuse TRUNCATE by trigger, even from the table owner. The migration itself fails if any of this is not true at the end. |
| 3. Direct history inserts | Reviewed: the backend does not need them. Every history entry comes from the restricted activity writer. |
| 4. Complete history | Every significant change in one update produces its own event: status, match decision, anonymization, inspection result, scan result, release, deletion, note redaction, candidate anonymization, merge and edit. Events hold identifiers, field names and check names only. |
| 5. Note erasure | The backend can overwrite a note only with the fixed text `[redacted]`, only when the application is anonymized and an erasure ledger entry of the right scope exists, and only once. A `note_redacted` event is recorded without the original text. Everything else stays refused. |
| 6. Scheduler concurrency | No change in Migration A, as instructed. Requirements recorded for the scheduler phase in `applications-acceptance-requirements.md`, section B, and noted in the Migration C draft. |
| 7. Deferred requirements | Recorded as mandatory acceptance requirements in `applications-acceptance-requirements.md`, section C. |

Objects: still 15 new tables, 1 restricted role, 13 functions. Changed: 4 functions rewritten (document guard, grant guard, note guard, activity writer); 3 columns added to the document table; 5 truncate triggers, 2 policies and 2 triggers' events added. Staff now also see a document's inspection status, and each staff member can see their own grants (identifiers and times only).

## 2. Results

PASS: 54 of 54. FAIL: 0.

### Candidate applications tests (42)

| # | Test | Result |
| --- | --- | --- |
| 01 | anonymous has no access to any new table | PASS |
| 02 | anonymous and staff cannot call service functions | PASS |
| 03 | signed in outsider sees nothing and cannot write | PASS |
| 04 | staff cannot create applications or candidates | PASS |
| 05 | service submission gets server reference status and event | PASS |
| 06 | only active unexpired vacancies accept applications | PASS |
| 07 | duplicate submission key is rejected | PASS |
| 08 | editor and admin status rules | PASS |
| 09 | submitted details and reference are immutable for staff | PASS |
| 10 | anonymized application is frozen for staff | PASS |
| 11 | email match is only a suggestion and admin decides | PASS |
| 12 | only admin changes candidates and history holds no values | PASS |
| 13 | new candidates start unverified and outside talent pool | PASS |
| 14 | notes are attributed and append only | PASS |
| 15 | activity history is append only for everyone | PASS |
| 16 | consent ledger | PASS |
| 17 | privacy notice versions | PASS |
| 18 | documents quarantine rules | PASS |
| 19 | request limit counts and blocks | PASS |
| 20 | request limit is concurrency safe | PASS |
| 21 | expired limit records are purged | PASS |
| 22 | email queue prevents duplicates and hides internals | PASS |
| 23 | data requests are admin only | PASS |
| 24 | retention settings | PASS |
| 25 | erasure log | PASS |
| 26 | end state of privileges | PASS |
| 27 | scan verdicts are final and retries are bounded | PASS |
| 28 | one live cv per application | PASS |
| 29 | download grants respect quarantine and are logged twice | PASS |
| 30 | scheduled process lock is single instance and recovers | PASS |
| 31 | email retries are bounded | PASS |
| 32 | hosted conditions are reproduced and neutralised | PASS |
| 33 | new documents cannot be inserted clean or released | PASS |
| 34 | release needs both checks in every combination | PASS |
| 35 | grant use is rechecked revoked staff | PASS |
| 36 | grant use is rechecked deleted document | PASS |
| 37 | grant use requires the same signed in staff member | PASS |
| 38 | expired grant is rejected | PASS |
| 39 | concurrent grant use succeeds exactly once | PASS |
| 40 | backend has only the privileges it needs | PASS |
| 41 | every significant change in one update is recorded | PASS |
| 42 | note redaction only inside a recorded erasure | PASS |

Tests 33 to 42 are new in revision 4. Tests 14 to 18, 24, 25, 27 and 29 were updated because the rules they check became stricter.

Where each requested negative test is:

| Requested | Test |
| --- | --- |
| Direct insertion of clean documents | 33 (nine variants, as backend and as table owner) |
| Release after only one successful check | 34 (all twelve combinations of the two results; only passed + clean releases) and 18 |
| Revoked staff access | 35 |
| Deleted document | 36 |
| Mismatched identity | 37 |
| Expired grant | 38 |
| Concurrent grant use | 39 (20 simultaneous attempts, exactly one succeeds) |
| Unauthorized TRUNCATE, UPDATE, DELETE, direct history manipulation | 40, and 14 to 17, 24, 25 |
| Several significant changes in one operation | 41 |
| Note erasure | 42 |

### Existing Careers tests (12)

| Test | Result |
| --- | --- |
| anonymous cannot access any underlying table | PASS |
| anonymous cannot write jobs | PASS |
| audit is append only for admin and editor | PASS |
| confidential private values in public fields block publication | PASS |
| confidential projection redacts private fields and hidden pay | PASS |
| definer owners have minimal privileges | PASS |
| editor cannot elevate or change sensitive fields | PASS |
| expiry enforced by database time without scheduler | PASS |
| lifecycle keeps first date and records actions | PASS |
| named approval only admin and invalidated on identity change | PASS |
| outsider sees no private rows and cannot insert | PASS |
| salary incomplete inconsistent or nonfinite rejected | PASS |

### Other checks

| Check | Result |
| --- | --- |
| Existing Careers objects unchanged: fingerprint of the 6 existing functions, 5 tables' columns, policies, grants, triggers, 3 restricted roles and memberships, before and after | PASS (identical: `604346e3198df8f5d333a704a89999f8`) |
| Second run refused on name collision | PASS |
| End-state assertions inside the migration (row security forced, no anonymous privilege, no surplus backend privilege, temporary membership removed) | PASS |
| Website tests (17) and build | PASS |

### NOT EXECUTED

| Item | Why |
| --- | --- |
| Hosted Supabase rollback rehearsal | Waits for your explicit approval of this SQL |
| Permanent migration and hosted post-execution checks | After the rehearsal results are approved |
| Whether hosted Supabase lets the migration remove the backend's default TRUNCATE, REFERENCES and TRIGGER rights | Reproduced locally with the same default privileges; proven on hosted only by the rehearsal. If it could not, the migration's own end-state check stops it and nothing is applied |
| Edge Function behaviour (issuing and using grants through a real session, streaming) | Functions do not exist yet; requirements in section A of the requirements document |
| Scheduler lock ownership | Scheduler phase |
| Deferred requirements, section C | Their own phases |

## 3. Remaining limitations

- The backend key remains trusted for what it is granted. It can anonymize an application and write an erasure ledger entry itself, so the note rule ties a redaction to a recorded erasure; it does not prove that an Admin approved that erasure. Admin approval is a function-level requirement.
- The database owner used for migrations can still disable triggers or truncate tables that are not append-only. That identity is not reachable from the site or the functions.
- The database verifies who uses a grant, not the one-time token; staff cannot read token hashes, so the token comparison is done by the function.
- A staff member can mark their own unused grant as used without receiving the file. This only adds a history entry in their own name.
- "Download started" means the grant was used. Completion in the browser cannot be recorded.
- Events written in the same operation carry the same time; their order within that instant is not defined.
- The database does not force inspection to be recorded before the scan; it forces both before release.
- Proposal sections 4, 6 and 7 describe the single-check wording of revision 3 in places; where they differ, this SQL and this document prevail. The proposal was not revised, as instructed.
