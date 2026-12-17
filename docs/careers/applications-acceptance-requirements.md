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
| Only positions set to the native application method accept web applications | 5 | Proposed in Migration B revision 1 (database rule in `careers_validate_application()`; not executed). The Edge Function must apply the same check before issuing an upload slot |
| Two simultaneous submissions with the same email cannot create two candidates or overwrite one | 5 | Same function, with a lock on the normalized email |
| A candidate merge can never form a loop | 6 | Database rule in a later migration, with tests for two-step and longer loops |
| The file released to staff is byte-for-byte the file that was inspected and scanned | 7 | Hash recomputed after the copy and compared with the stored hash before release |
| Erasure and retention physically delete the files from both buckets and the backup copy | 7, 8 | Function tests that list storage afterwards; backup removal marker |
| Withdrawing talent-pool consent and the candidate's talent-pool status always agree | 6 | Database rule in a later migration |
| An email is never sent twice for the same application and kind | 8 | Outbox uniqueness (already in Migration A) plus the provider's idempotency key |
| Authenticated, single-use document streaming | 6 | Section A |
| A restored backup never brings erased people back | 8 | Erasure ledger copy applied before a restored system is opened; recovery drill |

None of these blocks Migration A: each is added by a later migration or function and tested in its own phase.

## D. Outstanding test limitations from the hosted rehearsal of Migration A revision 4 (17 Dec 2026)

The hosted rollback rehearsal ran as one transaction in one database session. Four checks cannot be made that way. Each passed in the isolated hosted-like database (same PostgreSQL version, 17.12) but has **not** been executed on the hosted database. Each stays open until closed on hosted with fictional data, at the latest in phase 10 (acceptance testing), and before the launch gate.

| Test | Hosted result | Part not executed on hosted | Why | Covered so far by | How and when it is closed |
| --- | --- | --- | --- | --- | --- |
| 06 | Partial pass | An application to an active vacancy whose expiry date has passed is refused | Such a vacancy only arises as time passes; inside one transaction it would need the existing `careers_jobs` triggers switched off, which was deliberately not done | Closed and on-hold vacancies refused on hosted; expired case passed in the isolated database | After the permanent migration: one labelled fictional vacancy with an expiry a few seconds ahead, application attempted after it lapses, record removed afterwards. Needs approval because it writes a temporary vacancy |
| 20 | Partial pass | 16 simultaneous sessions hitting one request limit never exceed it | A rolled-back transaction is a single session | 40 sequential hits allowed exactly 25 on hosted; parallel case passed in the isolated database | After the permanent migration, parallel calls from separate connections with a fictional limit key; rows purged afterwards. Repeated through the real function in phase 5 |
| 30 | Partial pass | 20 simultaneous starts of one scheduled job produce exactly one run | Same | Sequential second start refused and expired lock taken over on hosted; parallel case passed in the isolated database | After the permanent migration with a fictional run, or at the latest with Migration C (phase 8), together with the lock-ownership test in section B |
| 39 | Not executed | 20 simultaneous uses of one download grant: exactly one succeeds | Same, and uncommitted rows are invisible to other sessions | Single-session reuse refused on hosted (test 29); parallel case passed in the isolated database | Phase 6, through the real download function with two staff sessions and a fictional PDF; a database-level parallel check is possible earlier with fictional rows |

None of the four concerns a rule that behaved differently on hosted in any executed part. The remaining risk is that row locking under real concurrency differs from the isolated database, which is unlikely on the same PostgreSQL version but unproven. No real candidate data is permitted before these are closed (launch gate).

## E. Requirements carried by Migration B (executed permanently 17 Dec 2026)

Sections A to D remain open and unchanged. Migration B adds:

| Requirement | Phase | Enforced by |
| --- | --- | --- |
| Native applications are switched on only by a separately approved migration, after the form, Edge Functions, secure storage, privacy notice and security controls are accepted | Launch gate | `careers_native_applications_enabled()` returns a fixed value; no API route can change it |
| `careers-apply` refuses an upload slot and a submission for a vacancy that is not native, not active, expired, or while native applications are off | 5 | Edge Function check, with the database rule as the final gate; test with fictional data |
| The public vacancy page shows the form only for a native vacancy and the external link only for an external one; a native vacancy that cannot currently accept applications says so | 5 | Frontend, from the `application_method` value in the public feed |
| The vacancy editor sends the application method explicitly and explains why Native cannot be published yet | With the execution of Migration B (needs authorization) | Frontend |
| Tests B16 to B19 are repeated on hosted with the real switch-on migration before any real candidate data | Launch gate | Hosted rehearsal of that migration |
| An application to an expired native vacancy is refused on hosted (B17, with test 06) | Before the launch gate | As for test 06, section D |


Hosted rehearsal of Migration B, 17 Dec 2026: 77 groups, 72 passed, 4 partial (06, 20, 30, B17), 1 not executed (39), 0 failed; rolled back and verified (see `migration-b-proposal.md`, section 10). Every requirement in sections A to E stays open and is carried forward unchanged; the limitations 06, 20, 30, 39 and B17 must be closed before any real candidate data.

Permanent Migration B and the editor adjustment are done (17 Dec 2026); the editor row above is closed. Everything else in sections A to E remains open.

## F. Carried forward from Implementation Package 2 (17 Dec 2026)

- The application page must render the form only after the server integration exists and Elias approves activation; today the page imports no form.
- Before activation: approved bilingual Privacy Notice with server-provided version, effective date and purposes; operational careers@sync-talent.io mailbox; legal confirmation of consent wording and retention periods.
- Re-test with the real submission path: nothing persisted in the browser, session replay and analytics capture no field values or file names, server re-validates every field and the PDF.
- Not executed in Package 2: External application link on a published vacancy in a browser (no published vacancy exists); HTTP response of the development preview address on a published build (bundle contents checked instead).

## G. Implementation Package 3 — Recruiter Experience (17 Dec 2026)

Frontend only. No database object, permission, policy, trigger, bucket or function was added or changed; hosted fingerprint after the package: `797c01db22ed77be5be29cf5815090b2 (590 lines)`, 0 applications, 0 candidates, 1 vacancy (external, draft), 1 account, 0 buckets, switch `SELECT false`.

Evidence levels: **DB** = the portal's real data-access code run against the isolated hosted-like database with fictional data (`tests/careers/recruiter/run.sh`, 19 checks); **UI** = browser checks in the development-only preview with fictional data (rules imitated, proves nothing about the database); **Unit** = `tests/careers/recruiter.test.ts`; **Hosted** = read-only checks on the hosted project.

| # | Test | Result | Evidence |
|---|---|---|---|
| 1 | Unauthenticated access denied | PASS | DB; Hosted (six tables 401 without a session; `/admin/applications` and `/admin/applications/:id` redirect to sign-in) |
| 2 | Unauthorized and inactive staff denied | PASS | DB (no role, deactivated role: nothing readable or writable) |
| 3 | Admin and Editor reading | PASS | DB |
| 4 | Role-restricted status actions | PASS | DB + Unit + UI |
| 5 | Unauthorized direct mutations rejected | PASS | DB (seven direct attempts refused) |
| 6 | Candidate data cleared when authorization is lost | PARTIAL | Code only (sign-out event, role re-check on focus and every two minutes clear the cache); needs a real signed-in session |
| 7 | Navigation and routes | PARTIAL | Routes build and redirect when signed out; the signed-in navigation needs a real session |
| 8 | Hosted empty state | PARTIAL | UI with an empty data set; Hosted has 0 applications and accepts the queries (200, empty); not seen signed in |
| 9 | Counters | PASS | DB + UI |
| 10 | Search and filters | PASS | DB + UI |
| 11 | Pagination and bounded loading | PASS | DB + UI |
| 12 | Table view | PASS | UI |
| 13 | Kanban, all seven statuses | PASS | UI |
| 14 | Switching views keeps filters | PASS | UI |
| 15 | Both views show the same state | PASS | UI (one query layer, one refresh) |
| 16 | Detail shows authorized fields | PASS | DB + UI |
| 17 | Related applications | PASS | DB + UI |
| 18 | Permitted transitions | PASS | DB + UI |
| 19 | Unauthorized transitions refused | PASS | DB |
| 20 | Terminal transitions: Admin + confirmation | PASS | DB (Admin only) + UI (confirmation) |
| 21 | Reopening | PASS | DB |
| 22 | Notes append-only | PASS | DB + UI |
| 23 | Activity history from recorded events | PASS | DB + UI |
| 24 | Consent: granted, declined, withdrawn, not recorded | PASS | DB + Unit + UI |
| 25 | Anonymized records | PASS | DB + UI |
| 26 | CV security labels | PASS | Unit + DB |
| 27 | Unknown or inconsistent states unavailable | PASS | Unit + UI |
| 28 | No download, signed URL or preview | PASS | DB (storage path, bucket, checksum unreadable; grant creation refused) + UI (no link) |
| 29 | Candidate data not persisted or transmitted | PARTIAL | UI: nothing in storage, cookies, address or request addresses in the preview. Not checked against the real portal; see limitation L2 |
| 30 | Public routes cannot reach candidate data | PASS | DB + Hosted |
| 31 | Desktop, tablet, mobile | PASS | UI (1280, 768, 390; no sideways overflow) |
| 32 | Keyboard and accessible status actions | PARTIAL | UI (status menu operated by keyboard, labelled controls); no screen-reader test |
| 33 | Positions, Clients, Dashboard, Account Security intact | PARTIAL | Build and existing unit tests pass; only the navigation list and a session check were added to the portal frame; not exercised signed in |
| 34 | Three Package 2 refinements | PASS | Unit + UI |
| 35 | Native submissions and publication disabled | PASS | Hosted (switch `SELECT false`); public apply page unchanged |
| 36 | External application behaviour preserved | PASS | Code unchanged except the heading/metadata frame; Hosted vacancy still external, draft |
| 37 | Fixtures and previews excluded from production | PARTIAL | Production build contains no fixture text; the HTTP response of `/dev/*` in a published build could not be served in the sandbox. **Outstanding production blocker until checked.** |
| 38 | Hosted fingerprint, records, permissions unchanged | PASS | Hosted |

Limitations and dependencies for later packages:

- **L1 Staff names.** A staff member can read only their own role row, so notes and history show "You", "Another staff member" or "System". Showing names needs a staff directory readable by staff (database change, later package).
- **L2 Search text in database requests.** The search words travel inside the encrypted request to the database API as part of its address and can appear in the hosted project's own request log. Keeping them out needs a database search function (later package). They never appear in the site's address, storage or cookies.
- **L3 Position search** matches position titles through the staff-readable position list (up to 1,000 positions, 100 matches per word).
- **L4 Notes on anonymized applications** are blocked by the interface; the installed database rule does not forbid them. Enforce in the database with the erasure work.
- **L5 Candidate match decisions** (a "suggested" match) are shown as information only; confirming or rejecting stays out of this package.
- **L6 CV status filter "Removed"** matches any application with a removed file, even if a newer file exists.
- **L7 Signed-in acceptance** on the hosted portal (tests 6, 7, 8, 29, 33) needs a staff session: Elias's own, or separately authorized temporary accounts.

Carried forward unchanged: sections A–F, tests 06, 20, 30, 39, B17, security advisor findings, External vacancy publication browser workflow, screen-reader testing, analytics protection.

Addendum, 17 Dec 2026 (preview access). The Lovable preview is a built copy of the site (`vite build --mode development`), not the development server, so `/dev/recruiter-preview` and `/dev/application-preview` answered "not found" there. Both now open when the build is a development-server or preview-mode build **and** the address is a local or Lovable preview address (`src/lib/dev-preview.ts`). Checked by building both ways: the production build (`vite build`) contains no fixture text and its `/dev/*` routes throw "not found" unconditionally; the preview-mode build contains the previews behind the address check. Test 37 stays PARTIAL until the response is seen on a published address.
