# Candidate applications — mandatory requirements for later phases

Recorded 17 Dec 2026 from Elias's independent review of Migration A revision 3. Each item is an acceptance requirement for the phase named; a phase is not complete until its items are demonstrated by tests. Nothing here is built yet.

## A. Document delivery (phase 6 portal, phase 7 inspection and scanning)

The database rules in Migration A revision 4 are the enforcement; the Edge Function must use them as follows.

1. Issue: the function verifies the caller's session, confirms an active Admin or Editor, creates the grant with the backend key for that verified staff id, with a lifetime of at most 5 minutes, and returns a random one-time token to that browser only. Only the token's hash is stored.
2. Use: the function receives the staff member's session and the token. It compares the token's hash with the stored one, then marks the grant used **through the staff member's own session, never with the backend key**. The database then re-checks: same staff member, still active, document still passed both checks, released and not deleted, not expired, not used. No row changed means refuse.
3. Only after that succeeds does the function read the file with the backend key and stream it to the browser in the same response. No storage link is ever given to the browser.
4. Responses carry no-store caching headers, a fixed PDF content type, a generated file name, and no detail about why a request was refused.
5. Two simultaneous requests with the same grant deliver the file once.
6. Logs contain grant and document identifiers only.
7. "Download started" in the history means the grant was used and delivery began; completion in the browser cannot be recorded.

## B. Scheduled processes (phase 8, Migration C)

The run register in Migration A prevents two runs from starting together, but a lock can expire while a slow worker is still running. Required before any schedule is enabled, with no additional infrastructure:

1. Bounded execution: each run has a hard deadline shorter than its lock and stops taking new items before it.
2. Ownership check: before every item, and before finishing, the worker confirms its run is still the running one and its lock has not expired; otherwise it stops without writing. This needs one small database function, to be added in Migration C and tested there.
3. Idempotency: every item is claimed with a per-row lease and processed so that repeating it changes nothing (email by idempotency key, scan by final verdict, backup by content hash, cleanup by marker).
4. A run that finishes after its lock expired is recorded as abandoned, not as succeeded.
5. Test: a deliberately stalled worker whose lock expires must not write anything after a second worker has taken over.

## C. Deferred requirements and where each is enforced

| Requirement | Phase | Enforced by |
| --- | --- | --- |
| Application, candidate, document record, consents and queued emails are created atomically, or not at all | 5 | One database function called by `careers-apply`, added by a later migration |
| The consent refers to the privacy notice version currently in force for the language used; recruitment consent is present and granted | 5 | Same function; refused otherwise |
| Only positions set to the native application method accept web applications | 5 | Migration B (application method on positions) and the same function |
| Two simultaneous submissions with the same email cannot create two candidates or overwrite one | 5 | Same function, with a lock on the normalized email |
| A candidate merge can never form a loop | 6 | Database rule in a later migration, with tests for two-step and longer loops |
| The file released to staff is byte-for-byte the file that was inspected and scanned | 7 | Hash recomputed after the copy and compared with the stored hash before release |
| Erasure and retention physically delete the files from both buckets and the backup copy | 7, 8 | Function tests that list storage afterwards; backup removal marker |
| Withdrawing talent-pool consent and the candidate's talent-pool status always agree | 6 | Database rule in a later migration |
| An email is never sent twice for the same application and kind | 8 | Outbox uniqueness (already in Migration A) plus the provider's idempotency key |
| Authenticated, single-use document streaming | 6 | Section A |
| A restored backup never brings erased people back | 8 | Erasure ledger copy applied before a restored system is opened; recovery drill |

None of these blocks Migration A: each is added by a later migration or function and tested in its own phase.
