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

Addendum, 18 Dec 2026 (Package 3 follow-up, recorded with Stage 4.1; no new development).

- **Count reconciled.** The Package 3 report said "30 PASS, 8 PARTIAL". The table above is the record and contains 38 tests: **31 PASS and 7 PARTIAL (6, 7, 8, 29, 32, 33, 37)**. The reported totals were a counting error; no result was changed or added.
- **Visual acceptance by Elias (manual, hosted portal and previews):** administrator sign-in; the Applications empty state on hosted; Table and Kanban; application detail; the Editor interface (fictional-data preview). On that evidence tests **7 and 8 are PASS (visual, by Elias)**. Current totals: **33 PASS, 5 PARTIAL (6, 29, 32, 33, 37)**.
- Evidence levels stay separate: visual acceptance (Elias); mocked browser tests in the preview; isolated database tests (19 checks); hosted read-only verification; **signed-in hosted tests that change data: none executed** (6, 29 and the write half of 33 remain open, L7).
- Preview routing corrected (addendum above). Production-build exclusion: evidence is the build contents reported on 17 Dec; **the response of `/dev/*` on a newly published address is still unchecked** (37).
- The independent code review of Package 3 covered only the last three changed files; that limited scope is carried forward.
- Spanish terms accepted by Elias: Por contrato, Temporal, Prácticas profesionales.
- L4 (notes on anonymized applications) is closed by Migration C once it is installed.

## H. Stage 4.1 — Secure application foundation (17–18 Dec 2026)

Nothing executed on hosted: fingerprint `797c01db22ed77be5be29cf5815090b2 (590 lines)`, vacancy `external:draft` (`d298c709…`), switch `SELECT false`, 0 applications, 0 buckets, functions not deployed (404). Details: `migration-c-proposal.md`, `scanner-feasibility.md`.

Evidence levels: **DB** = isolated hosted-like database, real roles, row security and triggers (single-session rehearsal `tests/careers/hosted_c/`, and `tests/careers/apply/` over separate connections in real time); **MOCK** = file store, bot check or inspection service replaced by a controlled stand-in; **LIVE-TEST-KEYS** = Cloudflare's public dummy keys; **Hosted** = read-only.

| Group | Test | Result | Evidence |
| --- | --- | --- | --- |
| Database | Migration A and B regression (01–34, 40, 41, E01–E12, X1–X3, adapted as listed in `adapt.py`) | PASS, with 06, 20, 30 partial as before | DB |
| Database | Staff permissions, vacancy lifecycle, confidentiality rules | PASS | DB (E01–E12, 08, 09) |
| Database | Native switch off by default: nothing opens, submits or publishes | PASS | DB (C02, C14, A09); Hosted |
| Database | Direct unauthorized mutation attempts | PASS | DB (C01, C09, C12, C13, D04, C03) |
| Database | Anonymized-record protection (applications, candidates, notes, documents, consents, links) | PASS | DB (C09, C10) |
| Database | Recruiter note restrictions | PASS | DB (C09, C10; recruiter suite 19/19 with Migration C) |
| Database | Atomic application and consent creation; rollback on partial failure | PASS | DB (C04, C07, A01, U04) |
| Database | Candidate identity relationships (no merge, no loop) | PASS | DB (C06, C11, A07, C02 concurrent) |
| Database | Download grant manipulation prevented | PASS | DB (C12; ten simultaneous uses, C01 of the backend suite) |
| Database | Document security state protection | PASS | DB (C13, 33, 34) |
| Processing | Valid application; missing fields; invalid lengths | PASS | DB + MOCK store (A01, A02, C05) |
| Processing | Invalid or inactive notice; notice changed during the session; missing consent; optional consent declined | PASS | DB (A03, A04, C05) |
| Processing | Duplicate retry; concurrent finalization; lost-response retry | PASS | DB, separate connections (A05, A06, A07) |
| Processing | Closed, external vacancy; switch off; closure between start and finalization | PASS | DB (A08, A09, C03, C08) |
| Processing | Expired vacancy; expiry between start and finalization | PASS in the isolated database in real time; **NOT EXECUTED in the single-session rehearsal** | DB (A08) |
| Upload | Authorized upload; unauthorized path; overwrite; missing upload; oversized; invalid content | PASS | **MOCK store** (U01, U02) |
| Upload | Expired authorization; repeated authorization; abandoned uploads; database failure after upload; finalization retry | PASS | DB + **MOCK store** (U03, U04, U05) |
| Abuse | Invalid, expired or replayed bot token; verification unavailable | PASS | **MOCK** transport (B01, B02); LIVE-TEST-KEYS (B03) |
| Abuse | Concurrent rate-limit requests; rate-limit failure; excessive outstanding uploads | PASS | DB, separate connections (B04, B05) |
| Release | Inspection passed but scan missing; scan passed but inspection missing; both passed for the same document | PASS | DB + **MOCK scanner and store** (D01, D02, C13) |
| Release | Mismatched checksum; replaced document; failed scanner; unknown result; unauthorized result; rejected or removed document | PASS | DB + **MOCK scanner and store** (D02, D03, D04, C13) |
| Release | Concurrent grant use | PASS | DB, separate connections |
| Hosted | Rollback rehearsal of Migration C | NOT EXECUTED (not authorized) | — |
| Hosted | Real bucket behaviour (signed upload, size limit, no overwrite), deployed functions, real Turnstile widget, real scanner | NOT EXECUTED (not authorized, not provisioned) | — |

Totals: 22 PASS, 1 PASS with a single-session limitation, 2 NOT EXECUTED, 0 FAIL. No mocked test counts as acceptance of live infrastructure.

Carried forward unchanged, to be closed on hosted with fictional data before any real candidate data: **06, 20, 30, 39, B17**, plus from this stage the single-session parts of C06, C08, C11, C12. Also open: sections A–G, security advisor findings, External publication browser workflow, screen-reader testing, analytics protection, production response of `/dev/*`, limited review scope of Package 3, approved Privacy Notice, careers@sync-talent.io, legal review of consent wording and retention.

Review follow-up, 18 Dec 2026: the independent review of Stage 4.1 found two medium defects in the staged backend (inspection queue never retried partial results or interrupted releases; early-freed quarantine locations could be re-used). Both corrected and tested (D06, U02 extended; backend suite 29 of 29, mocked store and scanner). Migration C unchanged.

Review corrections, 18 Dec 2026 (Migration C revision 2, findings C-R01 to C-R06): capacity counts every outstanding upload address; anonymization removes links, notes, file names and the details fingerprint in one statement; deadlines use the real clock; writers wait for an erasure in progress. Isolated evidence: rehearsal 70 groups (61 pass, 9 partial, 0 fail), backend 32 of 32, recruiter 19 of 19. Still open for the hosted rehearsal and Stage 4.2: the concurrent halves of C06, C08, C11, C12, C17, C19 and tests 06, 20, 30, 39, B17 on hosted; real Storage verification of released bytes; file deletion before anonymization in the erasure service (Package 5). Details: `migration-c-proposal.md` section 8.

Revision 3 rehearsal preparation, 18 Dec 2026: all 11 partial groups remain open until their outstanding components pass on hosted with fictional data. Stage 4.2 covers 06/B17, C06, C08, C11, C17, C19, C20 and C21; Package 5 covers scheduler concurrency 20 and 30. Secure-download concurrency C12 and carried-forward test 39 are scheduled for Stage 4.2 when that functionality is available, otherwise Stage 4.3. None is accepted by the rollback rehearsal alone.

Hosted rollback rehearsal of Migration C revision 3, 18 Dec 2026: 0 failed groups; rollback verified and temporary accounts deleted. Expected permanent fingerprint `77f8f9a1eee863f6b874319b590755c4 (609 lines)`. The rehearsal accepts none of the open items: the 11 partial groups (06, 20, 30, C06, C08, C11, C12, C17, C19, C20, C21) and tests 39 and B17 stay open with the stage assignments above. Result: 72 groups, 61 fully passed, 11 partial, 0 failed (the earlier figure of 59 was a manual counting error; no group was skipped).

Permanent Migration C revision 3 installed 18 Dec 2026 (fingerprint `77f8f9a1eee863f6b874319b590755c4 (609 lines)`, equal to the hosted rehearsal). This is schema installation only, not production activation or operational readiness approval: the 11 partial groups and tests 39 and B17 remain open with their existing stage assignments.

Stage 4.2A, 18 Dec 2026 (partial; stopped at a checkpoint). Preflight equal to the accepted baseline. Created on hosted: private buckets `careers-cv-quarantine` and `careers-cv` (PDF only, 10,485,760 bytes, no storage policy). Hosted, non-mutating evidence: visitors cannot see, list, read, upload to, overwrite, delete from or sign addresses for either bucket; no public address exists; an upload address issued by the backend is valid for 7,200 seconds, names exactly one object, refuses overwriting, and is refused for another object, another bucket or with an altered signature. Not done: the two functions are not deployed (this workspace cannot create Edge Functions; the reviewed source is unchanged in `supabase/staged-functions/` and packaged for deployment), so every test that needs the live endpoint, a real upload, a signed-in staff session, the caller-address header or Turnstile remains open, together with the 11 partial groups and tests 39 and B17. No candidate record, upload attempt, object, schedule or scanner exists; native applications remain off.

## I. Stage 4.2B — scanner deployed and qualified (21 Dec 2026)

Installed state and evidence: `deployment-register.md`. Results: `scanner-revision-3.md` section 10. Deployment and
qualification ran on hosted with synthetic input only; no candidate record, application or CV exists; native
applications are off and the Scheduler is paused. Qualification is not acceptance of the application process.

| Item | Result |
| --- | --- |
| Hosted qualification of the scanner (18 mandatory checks) | PASS, reported by Elias |
| Endpoint refusals of the three functions (8 checks) | PASS, run by Lovable |
| Database baseline after deployment (Migration D revision 1, vacancy, history, counts, buckets, switch) | PASS, read by Lovable |
| Storage link check (signed link of a synthetic quarantine object) | PASS, 7 of 7, run by Lovable |
| Deployed function source equals the package (versions 3, 4, 2) | NOT VERIFIED |
| T3 housekeeping accepted with its secret (`CAREERS_CRON_SECRET`) | NOT EXECUTED |
| T4 application context and start with a real Turnstile token and a PDF (`CAREERS_TURNSTILE_SECRET`, `CAREERS_ALLOWED_HOSTNAMES`) | NOT EXECUTED |
| T5 finalize, then erase | NOT EXECUTED |
| T6 signed upload on the real bucket | PARTIAL (address issued and refusals verified in 4.2A; no browser upload) |
| A fictional CV from submission through lease, inspection and release to the staff bucket | NOT EXECUTED |
| Infected or rejected CV stays blocked on hosted | NOT EXECUTED (local only) |
| Lease expiry, late result refusal, interrupted release recovery | NOT EXECUTED on hosted (local only) |
| Another Google identity with the right audience | PARTIAL: the Owner's token was refused by Supabase; no second service identity tried |
| Signature update source refusing; signatures older than 48 h | NOT EXECUTED on hosted (local only) |
| 150 s function limit under a real inspection | NOT EXECUTED |
| Container cold start, container memory, image size | NOT MEASURED |
| Actual billed consumption | NOT VERIFIED |
| Rollback by redeploying the saved functions | NOT VERIFIED |
| Secure CV download by staff (test 39, C12) | NOT EXECUTED (not built: Stage 4.3) |
| Scheduler concurrency (20, 30) | NOT EXECUTED (Package 5) |

Still open and unchanged: the 11 partial groups (06, 20, 30, C06, C08, C11, C12, C17, C19, C20, C21), tests 39 and B17,
D11 (partial), sections A to H, the approved Privacy Notice, careers@sync-talent.io, legal review of consent wording
and retention. Open requirement for the erasure service: remove a document's path from both buckets.

Constraint for the hosted acceptance run: the application history is append-only and applications are created only
through the native path, so fictional applications cannot be removed from the production database back to today's
baseline. Where the run takes place is Elias's decision (see `pre-launch-package.md`, section 2).

## J. Package 5 (21 Dec 2026): locally passed, hosted open

Local results in `docs/careers/package-5.md` section 2. Open for the hosted run (Package 6): Turnstile in a real browser; staff download with a real session (39, C12) and for an outsider; email delivery and domain authentication; R2 backup, verification and restore; maintenance triggered from Cloud Run; erasure and retention on hosted storage; reconciliation against real buckets; T3 to T6; all items of section I still open.

## K. Package 5 finalization and Package 6 preparation (21 Dec 2026)

| Item | Local | Hosted |
| --- | --- | --- |
| Migration E (10 rehearsal groups) | 9 full, E07 partial, 0 failed | NOT EXECUTED: rehearsal, post-check, permanent run |
| Admin-only gate for fictional vacancies (E11, P3) | pass | V01 to V04 of the acceptance run |
| Database export, consistency, ledger reconciliation, scrub before restore (E12) | pass | K01; database restore drill outstanding everywhere |
| Acceptance sequence, 31 checks | 28 pass, 3 not executed (S06, K01, R01) | NOT EXECUTED |
| Deployment and rollback script, 7 scenarios | simulated, pass | NOT EXECUTED |
| Cloud Shell trigger and measurement script, 5 scenarios | simulated, pass | NOT EXECUTED |

Permanently local-only by nature: S06 (late result needs the scanner's identity) and R01 (retention expiry needs months). Both are covered by the backend suite against the real database.

## L. Package 5 final review corrections (21 Dec 2026)

| Item | Local | Hosted |
| --- | --- | --- |
| A. Emergency stop, containment separate from clean-up: 8 interruption scenarios | pass (local simulation) | NOT EXECUTED; the stop script is used only if needed |
| B. One-snapshot export (Migration F, E13) and rehearsal (7 groups) | pass | NOT EXECUTED: rehearsal, post-check, permanent run |
| C. Erasure record before erasure; recovery refuses an incomplete ledger (E14) | pass | E01, K01 of the acceptance run (records appear in R2) |
| Recovery drill: total loss, fresh database, erasures applied, CVs restored, access last (E16) | pass, second local database | NOT EXECUTED: needs a separate project; rule suspension by the migration role and identity recreation NOT VERIFIED |
| D. Source comparison both ways, verified rollback | simulated against a stand-in CLI | NOT EXECUTED |
| Acceptance window fictional-only (Migration F trigger; V05, G01, G02; setup probe) | pass | NOT EXECUTED |

Unchanged from section K: S06 and R01 stay local-only by nature.
