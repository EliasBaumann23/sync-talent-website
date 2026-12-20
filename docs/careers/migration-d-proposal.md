# Migration D, revision 1: atomic security results (proposal)

Status, 20 Dec 2026: **prepared and tested in isolation only.** Nothing was executed on the hosted project.

## Why

Migration C stored the PDF inspection result and the malware scan result independently, each final once stored. A
"passed" from one inspection could therefore combine with a "clean" from a later one whose other half was a rejection
or an infection, and the document became releasable. A stored pair could also never be replaced, so a later negative
verdict was dropped and an expired pair could not be inspected again.

## What changes

Two function bodies are replaced: `careers_guard_document` (trigger) and `careers_record_document_checks` (backend
operation). No table, column, constraint, index, policy, role, permission, trigger, bucket or schedule changes. No row changes.

| Rule | Where it is enforced |
| --- | --- |
| "passed" and "clean" are stored only together, by one row update | trigger (every writer, the backend key included) and function |
| A positive result beside an incomplete one is not stored; the attempt is counted | function |
| A negative result is always stored, is final, and replaces a stored positive result before release | trigger and function |
| A pair is withdrawn only as a pair; a stored result is never edited in place | trigger |
| Release is a separate step and needs a pair younger than 24 hours at the real time of release, after every lock wait | trigger |
| A pair older than 24 hours is withdrawn when the next result arrives, so a fresh inspection can be recorded | function |
| The stored file no longer matches the checksum of a stored pair: the pair is withdrawn | function |
| Every result of a released document is final | trigger and function |
| Checksum binding, document identity, release, deletion, redaction and anonymization rules | unchanged |

The existing audit trigger is not changed. It already writes one history entry per status change, so the history shows
a withdrawn pair (`document_inspection_pending`, `document_scan_pending`), a replacing negative result and a fresh pair.

## Verified before writing (hosted, read-only, 20 Dec 2026)

Both functions: owner `postgres`, caller's rights (not SECURITY DEFINER), `search_path=pg_catalog`, EXECUTE for `postgres`
and `service_role` only. Table `careers_application_documents`: forced row security; `service_role` holds INSERT, SELECT,
UPDATE (no DELETE, no TRUNCATE); `authenticated` holds SELECT on 13 columns only; `sync_careers_grant_consumer` SELECT on
6 columns; `anon` nothing. Two triggers, both enabled. 0 document rows.

## Design decisions

- **No request identifier column.** The trigger sees one row update at a time, so "both halves in this update" is exact
  and does not depend on timestamps; `now()` is not used as proof. A stored identifier would be supplied by the same
  caller and would prove nothing more.
- **What the database cannot prove.** That the two values of one call come from one scanner answer. The backend takes
  them from a single validated answer (request, document, checksum, time, policy version) and nothing else calls the
  function. A holder of the backend key can still write a fabricated pair in one statement, as before Migration D.
- **Renewal is a withdrawal followed by a new pair**, so the unchanged audit trigger records both.
- **The 24-hour period** is written as `interval '24 hours'` once in the trigger and twice in the function, and as
  `MAX_REUSED_RESULT_AGE_MS` in the backend. The database value decides.
- **Superseded expectations.** Earlier acceptance tests that expected a stored positive result to be final before
  release (Migration A tests 20 to 26, Migration C test C13) describe the old rule and are replaced by D01 to D14.

## Files

| File | SHA-256 |
| --- | --- |
| `docs/careers/proposed-applications-migration-d.sql` (212 lines, LF) | `6068ccae7b66b6654bf806272425e668dcbac49a10fea0247d853b43c58f21c0` |
| `docs/careers/migration-d-hosted-rehearsal.sql` (546 lines, LF, no placeholders) | `a0e9571310fc7ba537e14c438abd373df3bcd9b759ee807ebcbf48476254ce77` |
| `docs/careers/migration-d-postcheck.sql` (read-only) | see the archive manifest |

The rehearsal needs no temporary sign-in identity. It starts only on fingerprint `77f8f9a1eee863f6b874319b590755c4 (609 lines)`
and vacancy checksum `d298c7094a4ea8024297754a52a64c36`, always ends in `REHEARSAL_RESULT`, and is followed by `ROLLBACK`.
Inside the transaction it shortens the 24-hour period to 2 seconds for two test groups, restores the original text and
compares the fingerprint (D15). Expected result: 16 groups, 15 full, 1 partial (D11), 0 failed. The fingerprint after
Migration D keeps 609 lines; its value is reported by the rehearsal and becomes the expected value of the permanent run.

## Local results (isolated hosted-like database, fictional data)

| Run | Result |
| --- | --- |
| Rehearsal file, LF and CR+LF | 16 groups: 15 full, 1 partial (D11 single session), 0 failed; rolled back, nothing left |
| Separate connections (`tests/careers/hosted_d/concurrency.sh`) | 8 of 8 |
| Backend contract, no database | 11 of 11 |
| Backend integration with Migration D, mock scanner | 39 of 39; S05 and S06 against the real local scanner NOT EXECUTED |
| Complete scanner suite and revision tests, real engines | 22 of 22 and 16 of 16 |

Brief item to test group: 1 D01, 2 D02, 3 D03, 4 D04, 5 D05, 6 D06, 7 D07, 8 D08, 9 D09, 10 D10, 11 D11 + K1 to K5c,
12 D12, 13 D13, 14 D14.

## Open

- Hosted rollback rehearsal: prepared, not authorized, not executed.
- D11 stays partial on hosted by construction; it is covered locally with separate connections.
- The deployed functions (version 1) still submit results the old way. After Migration D they stay fail-closed
  (a lone positive is simply not stored), but the corrected staged backend must be deployed with it.
- K2 only ever observed the release winning the race; the opposite order is covered deterministically by K3.
