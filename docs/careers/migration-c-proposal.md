# Stage 4.1 — Migration C (application security hardening) and staged backend

Prepared 17–18 Dec 2026. **Nothing in this document has been executed, created or deployed on the hosted project.**
Proposal SQL: `docs/careers/proposed-applications-migration-c.sql` (**revision 3**: 585 lines, 52,477 bytes, LF, SHA-256 `56395f865a39f4c25aa556a3982673ef5a05b6aa7949ba9abb120f2b4e41e3d9`; revision 2 was 575 lines, `d1dc6fbe…890dcf`; revision 1 was 490 lines, `8c246845…d406e3`. What revision 2 changed: section 8).

## 1. Hosted baseline (read-only, 17 Dec 2026 23:45 UTC and again 18 Dec 00:11 UTC)

| Check | Result |
| --- | --- |
| Fingerprint | `797c01db22ed77be5be29cf5815090b2 (590 lines)` — equals the accepted baseline |
| Existing vacancy | 1, `external:draft`, record checksum `d298c7094a4ea8024297754a52a64c36` (unchanged) |
| Native switch | `SELECT false` |
| Applications, candidates, documents, consents, notices, upload attempts, download grants, limit counters | 0 each |
| Staff / accounts | `admin:true:e.baumann@sync-talent.io`; 1 account |
| Storage buckets, storage policies, scheduler extensions | 0, none, 0 |
| Edge Functions `careers-apply`, `careers-housekeeping` | HTTP 404 (not deployed) |
| Region | Database address is in AWS `us-east-1` (N. Virginia), from Amazon's published address ranges; PostgreSQL 17.12 |

No discrepancy. Existing objects are reused: no new table, no second limit, audit, consent or document mechanism.

## 2. Migration C: what changes and why

One transaction, fails if already applied, ends with assertions that abort everything if the end state is not exactly as designed.

| Change | Security purpose (brief section) |
| --- | --- |
| `careers_upload_intents.token_sha256`, `.payload_sha256` | The browser proves ownership of a submission attempt with a random token (only its hash is stored); the submitted details are bound to the attempt so a retry returns the first result and a different payload is refused (5.5) |
| `careers_application_documents.inspection_sha256`, `.scan_sha256` + 2 constraints | Each security result must name the checksum of the bytes actually examined and it must equal the document's own; a result for other bytes cannot be stored, by anyone (5.7) |
| `careers_validate_application()` replaced | Anonymization is one-way, server-dated, needs a recorded erasure, and clears every personal field itself; afterwards no caller, backend included, can write a personal field or link back. No application may point to an anonymized or merged candidate (5.1, 5.5) |
| `careers_validate_candidate()` replaced | Same for candidates. Merges stay flat with a row lock, so a loop of any length is impossible, also under simultaneous requests (5.1, 5.5) |
| `careers_stamp_staff_row()` replaced | No note on an anonymized application (closes Package 3 limitation L4); no new consent for an anonymized person, only a withdrawal (5.1) |
| `careers_guard_document()` replaced | No document for, and no release into, an anonymized application; a file name can only be replaced by `[redacted]` after anonymization; result checksums are part of the final result (5.1, 5.7) |
| `careers_guard_download_grant()` replaced | Issue and use also require that the application is not anonymized (5.1, 5.6) |
| Staff permission `UPDATE (used_at)` and policy `careers_grants_use_own` removed | Staff could mark their own grant as used by writing to the table, without the token and without a download (5.6) |
| New `careers_use_download_grant(token)` + restricted role `sync_careers_grant_consumer` | The only way to use a grant: needs the secret token, acts for the signed-in staff member only, one answer for every refusal; the unchanged trigger re-checks staff status, expiry, single use and document. It is the one new SECURITY DEFINER function, needed because staff no longer hold the column permission; its owner cannot log in and can do nothing else (5.6, 5.8) |
| New `careers_upload_intent_open(...)` (backend only) | Re-checks the vacancy and the switch, caps unfinished uploads per vacancy and in total, and chooses the storage location itself (5.3, section 7, section 10) |
| New `careers_submit_application(...)` (backend only) | Candidate or match suggestion, application, document record and both consent records are written together or not at all; vacancy, switch, notice in force and required consent are re-checked at that moment; idempotent per attempt; same-email submissions are serialised and never merged (5.2–5.5) |
| New `careers_record_document_checks(...)` (backend only) | Stores the two results independently, bound to the checksum; anything malformed or for other bytes is a failed attempt, never a result (5.7) |
| `careers_role()` and `careers_actor()`: one extra execute permission each (for the restricted role) | Lets the unchanged trigger verify the staff member inside the new function. Granted as in the approved repair of 7 Dec 2026 (temporary inherit-only membership, removed in the same transaction) |

Preserved (asserted in the migration and re-tested): owners, permissions, settings and triggers of the six replaced functions (revision 2 adds `careers_block_change`); every table's row security; no anonymous permission anywhere; no TRUNCATE for the backend; the native switch stays `false`; no row is changed.

Function text checksums after Migration C revision 3 (LF, isolated database): `careers_block_change=9bc03565a13c1c853451ed6416225090`, `careers_guard_document=cf5ba963e8ca3d1d31095f9fa001efab`, `careers_guard_download_grant=7539ca42421b53821538bbf18e563103`, `careers_stamp_staff_row=3a776c94f91f53ef61fca86e1e036030`, `careers_validate_application=a3f5858c2dd9b4510968da0393ddfa73`, `careers_validate_candidate=997bbba26e6c19990eaf0dac6d959d8d`; new: `careers_erase_application_links=1dca3dcefc0af3e3b2cd861592cc9d4e`, `careers_use_download_grant=f4fe58fe34fb22fbe07d9a9b4670c74c`, `careers_upload_intent_open=f8c840461c50f4253208602dd8bf847e`, `careers_submit_application=e700237a3c954f6d18dd5a45d50df32c`, `careers_record_document_checks=0383e21aaa8b1f8b34129e272d6285e1`.

### Known limitations

1. The backend key can still insert an application row directly (needed later for imports); the all-or-nothing guarantee is that of the controlled function, which is the only path the staged backend uses.
2. Anonymization does not clear `careers_candidates.source_reference` (a permanent origin field) or `careers_data_requests.outcome_note` (Admin-only legal record). Both are free of candidate text by convention, not by rule.
3. "Approved and active" notice means the newest row in force for the language. The table has no separate approval flag; an Admin inserting a row activates it. None exists on hosted.
4. A withdrawal of consent may still be recorded for an anonymized record (non-personal legal trace).
5. The released bucket keeps the installed name `careers-cv` (a database constraint names it); the brief's suggested `careers-cv-released` would need a schema change without a security benefit.
6. Queued emails are not created by the submission function; that line is added with the email stage.
7. The scheduler lock rule "a run that finishes after its lock expired is recorded as abandoned" (register B.4) is not in this migration; the staged maintenance code checks ownership before every item instead. To be closed with the schedules migration (the earlier draft `proposed-applications-migration-c-schedules.sql` becomes a later migration).
8. A vacancy expiring during an upload, and every simultaneous-request rule, cannot be exercised in a rolled-back hosted rehearsal (single session, fixed clock). All passed in the isolated database with separate connections and real time.

## 3. Private storage (prepared, not created)

| | `careers-cv-quarantine` | `careers-cv` (released) |
| --- | --- | --- |
| Public | No | No |
| Size limit / types | 10 MB / `application/pdf` (supplementary only) | 10 MB / `application/pdf` |
| Storage policies | **None** | **None** |
| Who can write | The browser, to the one object the backend signed for that attempt; the backend | The backend only, after both results are stored for the same checksum |
| Who can read | The backend only | The backend only; staff through the logged download function (Stage 4.3) |
| Object name | `<random uuid>/<random uuid>` chosen by the database; no name, email or file name | Same path as in quarantine |

With no policy on either bucket, no anonymous or staff session can list, read, write or overwrite anything; only the service key inside the functions can. Creation is two calls of the bucket tool with these values, at the approved time.

Upload mechanism: a signed upload address for exactly one object. Verified from Supabase's documentation ([reference](https://supabase.com/docs/reference/javascript/file-buckets-createsigneduploadurl), [upload FAQ](https://supabase.com/docs/guides/storage/uploads/faq), read 17 Dec 2026): it is valid for 2 hours, the lifetime cannot be shortened, a single address cannot be revoked, and overwriting is only possible if the address was created with the overwrite option (it is not). Consequences built in: the attempt itself expires after 15 minutes in the database; a second upload to the same object is refused; an attempt counts as "unfinished" for 135 minutes and is only then cleaned up, so nothing can arrive after cleanup; an uploaded object is neither an application nor an approved document until finalization re-reads it, checks size and PDF frame, and computes its SHA-256. **Not verified against a live bucket** (none exists): Stage 4.2.

Cleanup: `careers-housekeeping` task `upload_cleanup` removes the object and marks the attempt for every attempt older than 135 minutes that was never finalized; a file that fails the basic check at finalization is removed at once and its attempt ended, but it keeps counting as unfinished until the signed address has expired and is then swept once more. The location of a released or deleted document is swept the same way, so a late second upload through a still-valid address cannot stay in quarantine.

## 4. Staged backend (source only, outside `supabase/functions/` so it cannot be deployed by accident)

| File | Content |
| --- | --- |
| `supabase/staged-functions/README.md` | Deployment steps, configuration block, secret names |
| `careers-apply/index.ts` | Public endpoint: origin allowlist, size-capped body, wiring |
| `careers-housekeeping/index.ts` | Internal endpoint: refuses every call without the scheduler secret |
| `_shared/careers/apply.ts` | `context`, `start`, `finalize` |
| `_shared/careers/validation.ts` | Server copy of the form's field rules, file-name cleaning, basic PDF frame check |
| `_shared/careers/turnstile.ts` | Server-side Turnstile verification, fail closed |
| `_shared/careers/scanner.ts` | Inspection contract, strict answer validation, release step |
| `_shared/careers/housekeeping.ts` | Abandoned-upload cleanup, inspection queue with leases and bounded retries |
| `_shared/careers/config.ts`, `ports.ts` | Limits and defaults; database client, hashing |

Contract for the existing form (one endpoint, JSON, `POST`):

| Step | Request | Answer |
| --- | --- | --- |
| `context` | `slug`, `language` | `accepting`, or `reason` (`closed`, `disabled`, `notice_unavailable`); the notice in force (`id`, `version`, `effective_from`, `public_url`) |
| `start` | `slug`, `turnstile_token` | `attempt_id`, `attempt_token`, `expires_at`, `upload` (`url`, `token`, `PUT`, `application/pdf`, `max_bytes`) |
| browser | uploads the PDF to `upload.url` | — |
| `finalize` | `attempt_id`, `attempt_token`, `language`, `notice_id`, `recruitment_consent`, `talent_pool_consent`, `cv_filename`, `fields` (`first_name`, `last_name`, `email`, `phone`, `location`, `position`, `linkedin_url`, `comments`) | `reference` — means "received", never "safe" or "released" |

Refusal codes (HTTP status): `invalid` 422 with field names, `consent_required` 422, `cv_invalid` 422, `cv_missing` 409, `closed` 409, `disabled` 409, `notice_changed` 409, `notice_unavailable` 409, `conflict` 409, `attempt_unknown` 404, `attempt_expired` 410, `bot_check_failed` 403, `rate_limited` 429, `busy` 503, `temporary` 503. For the form's three states: `closed` → closed; `disabled`, `notice_unavailable` → disabled; `notice_changed` → show the new notice and ask again; everything else → temporary, except `invalid`/`cv_invalid`, which name the field. The form's `SubmissionResult` type needs these two additions when it is connected (Stage 4.2). The form's length limits for location and position were aligned with the database (160; were 200).

Never taken from the browser: storage path, application status, reference, timestamps, candidate link, security results, staff role.

Idempotency: the attempt is the idempotency unit. Its key is generated and kept by the database; the browser holds only the attempt token. Finalizing twice with the same details returns the same reference; with different details, `conflict`; without the token, `attempt_unknown`. A new attempt by the same email is a separate application, flagged as a repeat and as a suggested match for an Admin; nothing is merged or overwritten and the visitor learns nothing.

Request limits (initial values, changeable through the `CAREERS_LIMITS` secret without a code change; counters are keyed daily hashes, no address is stored, rows expire after two windows):

| Limit | Value | Reason |
| --- | --- | --- |
| Form context per origin / global | 60 per 10 min / 3,000 per hour | Cheap read; generous |
| Start per origin | 6 per 10 min and 20 per day | Several real applicants behind one office or mobile address still pass |
| Start per vacancy / global | 60 per hour / 200 per hour | Bounds storage growth whatever the origin claims |
| Finalize per origin / per attempt / global | 20 per 10 min / 6 per 10 min / 600 per hour | Allows retries after errors |
| Invalid requests per origin | 15 per 10 min | Then every request from that origin is refused for the window |
| Unfinished uploads per vacancy / total | 25 / 100 | At 10 MB each, at most 1 GB can sit in quarantine |

If the counter cannot be reached, every request is refused (`temporary`). To verify on hosted in Stage 4.2: which request header carries the caller's address as set by the platform itself.

Turnstile readiness: secret `CAREERS_TURNSTILE_SECRET`, allowed hostnames `CAREERS_ALLOWED_HOSTNAMES`, action `careers_apply`. No secret, a Cloudflare test secret, a timeout or an unreadable answer refuse every start. No widget exists; no secret was requested.

## 5. Isolated test results (fictional data; nothing on hosted)

| Suite | What is real / mocked | Result |
| --- | --- | --- |
| Rollback rehearsal on the hosted-like local database (`tests/careers/hosted_c/run_local.sh`), LF and CR+LF | Real database, real roles and row security; one session | 72 groups: **61 pass, 11 partial, 0 fail** (revision 3). 21 Migration C groups (336 checks) + earlier tests 01–34, 40, 41, E01–E12, X1–X3 |
| Staged backend (`tests/careers/apply/run.sh`) | Real database through the same API layer as hosted, separate connections, real time. **Mocked: file store, bot check, inspection service** | **34 of 34 pass** (revision 3), incl. three live calls to Cloudflare's public test keys (dummy keys, no account) |
| Recruiter workspace with Migration C applied | Real database | 19 of 19 pass |
| Site unit tests | — | 47 pass; build OK |

Partial in the single-session rehearsal (each has a part that needs separate sessions or passing time, marked NOT EXECUTED there and **passed in the isolated database**): C06 simultaneous finalizations and same-email submissions; C08 vacancy expiring during the upload; C11 opposite merges; C12 simultaneous grant uses (carries 39); 06 expired vacancy; 20 parallel limit hits; 30 parallel job starts (not re-run here).

Earlier tests adapted for Migration C (`tests/careers/hosted_c/adapt.py` lists every change): fixtures that write a result directly now also write the checksum; tests 10 and 41 record an erasure before anonymizing; lists of privileged functions and column permissions name the new role; dropped because Migration C replaces what they tested: 35–39 → C12, 42 → C10, X4 → C01.

Isolated fingerprint before `079d676c9e3efe971a873f45ce2ef6cb (703 lines)`, after Migration C `c967a0868bd7118966480140f06c065f (722 lines)` (revision 3), identical with LF and CR+LF. These are local values only; the hosted reference will be the hosted rehearsal's own "AFTER MIGRATION C" line.

## 6. Hosted rollback rehearsal (prepared, not run)

File `docs/careers/migration-c-hosted-rehearsal.sql` (revision 3: 1,717 lines, 190,051 bytes, LF, SHA-256 `26fb5de3b986b250b714d7ac79f4f8b59a90c65f352a18a98c0f8a78165efa4b`). It contains **four placeholders** (`REPLACE-WITH-TEMPORARY-…-ID`) and refuses to start with them (`REHEARSAL_NOT_STARTED`). No COMMIT, final statement always raises `REHEARSAL_RESULT`, trailing `ROLLBACK`; no trigger or row security is switched off; it refuses to start unless the fingerprint equals `797c01db… (590 lines)`.

Needed for the run, after authorization: four temporary Auth accounts as for Migration B (Admin, Editor, signed-in outsider, Editor who is deactivated during the test), `rehearsal-c-*@example.invalid`, sign-in blocked, no email sent, deleted afterwards whatever the outcome. Then the final file is rebuilt with their ids (`tests/careers/hosted_c/build.sh`) and its checksum reported.

Expected on hosted: 72 groups, 61 pass, 11 partial (06, 20, 30, C06, C08, C11, C12, C17, C19, C20, C21: all need a second session or real elapsed time), 0 fail; the line `FINGERPRINT BEFORE … AFTER MIGRATION C …` gives the definitive post-migration fingerprint. Afterwards: `docs/careers/migration-c-postcheck.sql` (read-only; run on hosted today as a syntax check: every value as expected for the current state).

## 7. Independent code review (18 Dec 2026)

Two medium findings, both in the staged backend, both corrected and covered by tests (suite now 29 of 29); Migration C itself is unchanged (same checksum).

1. A document with only one stored result, or whose release step was interrupted, was never picked up again. The queue now also takes documents with a pending inspection or with both results stored, skips the second inspection in the latter case, replaces a broken copy in the released bucket, and stops retrying three days after submission.
2. A quarantine location freed early (invalid file, or after release) could be written again through the still-valid signed address and would never be cleaned. Such attempts now stay counted as unfinished until the address has expired and are swept then.

Left open by the review and unchanged: which request header carries the caller's address (Stage 4.2); the two new checksum constraints validate existing rows, so the migration aborts as a whole if a document with a stored result already existed (none exists on hosted).

## 8. Revision 2: independent review corrections C-R01 to C-R06 (18 Dec 2026)

Scope: Migration C, three lines of the staged cleanup, and focused tests. Nothing ran on hosted except the read-only post-check (all values as expected, see the end of this section).

| Finding | Before | Revision 2 | Evidence |
|---|---|---|---|
| **C-R01** upload capacity | Only unfinished, not-removed attempts counted, so a finished, refused or early-removed attempt freed its slot while its signed upload address (2 hours, not revocable) still worked | Every attempt counts for 135 minutes from the real moment it was opened (2 hours + 15 minutes margin; the address is issued seconds after), whatever became of it. The opening time and expiry are stamped with the real clock. Cleanup now claims an attempt in the database before removing its file; the claim and a finalization of the same attempt wait for each other | C15 (finished, refused, removed, lapsed: all counted; 134 minutes still counted, 136 not); R01a (same through the backend, late arrival swept); R01b (12 forced races: finalization first 5 times, cleanup first 7, an accepted CV never removed) |
| **C-R02** anonymization | Direct fields were emptied; links to the candidate, the suggested candidate and an earlier application stayed; so did the candidate link on history and consent rows, notes and file names until a separate step, the candidate's origin note, and the fingerprint of the submitted details | An application is anonymized only with an erasure recorded for that application and after its documents are marked deleted. In the same statement: the three links are emptied, later applications stop pointing to it, notes and file names become `[redacted]`, history and consent rows keep the application but lose the candidate, the details fingerprint is removed. A candidate is anonymized only after its applications and merged records; open suggestions pointing to it lapse; origin note and merge link are emptied. The append-only rule gets one exception: the backend may empty the candidate link of a history or consent row of an anonymized application, nothing else | C16 (22 checks), C09, C10; R06 end state |
| **C-R03** merges | No change needed | Self-merge is refused by the installed constraint `merged_into <> id` (Migration A). Loops, chains, unknown, merged or anonymized targets and anonymized sources are refused by the trigger; the target row is locked | C11 (11 checks, incl. self-merge); C02 (six pairs of simultaneous opposite merges, separate connections) |
| **C-R04** real time | Deadlines compared with the time the transaction began | Attempt expiry, vacancy expiry and the notice's effective date use the real clock, after the wait for the attempt's row and again immediately before anything is written (after the wait for the email lock). The vacancy is checked after the capacity lock when an attempt is opened | C17 (deadline passes inside one transaction: refused although the transaction's own clock still says valid); R04 (attempt and vacancy expire during a real 3-second lock wait: refused, nothing written) |
| **C-R05** checksums | No change needed | Installed: `sha256` is `NOT NULL` with a 64-hex-digit check and cannot change. Revision 1's two constraints require a stored result's checksum to equal it, which excludes NULL | C18 (10 checks: missing, malformed, changed, absent or different result checksum all refused) |
| **C-R06** erasure under concurrency | Notes, document insert and release waited for an erasure; consents, grant issuance and candidate links did not | One rule: every writer that adds personal data, a link or an authorization first takes a shared lock on the application (or candidate) row that the erasure holds exclusively, then re-reads it. Added to consents, grant issuance, candidate links and the link to an earlier application | C19; R06 (five writes started during an erasure in progress: all wait, all refused; a grant issued before the erasure is unusable; a link attempted during the erasure of a person is refused) |

Remaining limitations

- **Download in progress.** A grant used in the instant before an erasure commits has already produced a file link (60 seconds). The database cannot recall it. The erasure service must delete the file from storage first, which makes the link fail; the database enforces the order "marked deleted, then anonymized" but cannot see storage itself (Stage 4.2 and Package 5).
- **Kept on purpose, Admin-only:** the erasure ledger (identifiers, scope, reason) and the data-request register, including its free-text outcome note. They are the evidence that a request was handled; clearing them automatically would destroy it. Their identifiers point to emptied records. Retention and a wording rule for the outcome note belong to Package 5.
- **Kept on deleted document rows:** size and SHA-256 of the file. They identify a CV only for someone who already holds the same file, and are needed to remove backup copies.
- **History rows** keep event type, date and the staff member; only the candidate link goes. A suggestion that lapses through an erasure is recorded as "match rejected" without an actor.
- **Caps now include successful applications:** with the defaults (25 per vacancy, 100 in total per 135 minutes) a 26th applicant to one vacancy within that window is asked to try again later. Configurable without a code change.
- **Single session:** C17 and C19 cannot run their concurrent halves inside a rolled-back rehearsal (9 partial groups in total). R01b's race needs an attempt that is both old and still valid, which the database never produces; the test rewrites the row to force it.
- **C-R05, Stage 4.2 with real Storage:** after the copy to `careers-cv`, read the released object back, recompute its SHA-256 and size, compare with the stored values before marking it released (the staged code does this against the stand-in store); confirm that Storage refuses to overwrite an existing object in both buckets, and that a file changed in quarantine after submission is blocked.
- Permissions of the hosted project can only be proven by the hosted rehearsal.

Results: local rehearsal 70 groups, 61 pass, 9 partial, 0 fail, LF and CR+LF identical; isolated fingerprint before `079d676c9e3efe971a873f45ce2ef6cb (703 lines)`, after `c4443fa6080b047f3f066c3216cd6aa1 (722 lines)`; backend 32 of 32 (file store, bot check and scanner are stand-ins); recruiter workspace 19 of 19.

Hosted, read-only post-check 18 Dec 2026 after the work: fingerprint `797c01db22ed77be5be29cf5815090b2 (590 lines)`, vacancy `external:draft` (`d298c7094a4ea8024297754a52a64c36`), staff `admin:true:e.baumann@sync-talent.io`, 1 account, switch `SELECT false`, 0 new columns, functions, roles or triggers, 0 buckets, 0 scheduler extensions, record counts `1,2,0,1,1,0,0,0,0,0,0,0,0,0,0`. Additional expenditure USD 0.

Revision 3 (18 Dec 2026), two further review findings, isolated only, hosted not touched:

- **C-R07** A withdrawal now takes the same locks as every other consent row (candidate, then application) and names a candidate next to an application only while that candidate is the person of that application; otherwise it is recorded for the application alone. Earlier consent rows are untouched. Tests: C20 (12 checks), R07 (withdrawal during an erasure and erasure during a withdrawal, separate connections).
- **C-R08** `careers_submit_application()` selects the notice in force again after the wait for the email lock and before the first write; a different notice returns `notice_changed` and writes nothing. Tests: C21, R08 (notice takes effect during a real 3-second lock wait).
- Results: rehearsal 72 groups, 61 pass, 11 partial, 0 fail (LF and CR+LF identical); backend 34 of 34; recruiter 19 of 19. The figures in the revision 2 text above are superseded by the values in sections 1, 2, 5 and 6.

Hosted rollback rehearsal, revision 3, run by Elias 18 Dec 2026 (file SHA-256 `1f4e47fb…f63ba3`): `P0001 REHEARSAL_RESULT`, 72 groups: 61 fully passed, 11 partial, 0 failed, as in the isolated run (the first report of 59 was a manual counting error, confirmed by Elias from the original output; no group was skipped). Fingerprint before `797c01db22ed77be5be29cf5815090b2 (590 lines)`; after Migration C `77f8f9a1eee863f6b874319b590755c4 (609 lines)` — **the expected fingerprint of the permanent installation**. Read-only post-check afterwards: baseline fingerprint restored, no Migration C column, function, trigger, role or permission left, six replaced functions back to their Migration B text, vacancy `external:draft` (`d298c7094a4ea8024297754a52a64c36`), 2 history rows (latest 17 Dec 2026), record counts `1,2,0,1,1,0,0,0,0,0,0,0,0,0,0`, switch `SELECT false`, 0 buckets, 0 scheduler extensions, functions not deployed (404), 0 leftover locks. The four temporary accounts were deleted; 1 account remains (`admin:true:e.baumann@sync-talent.io`), sign-up still disabled, email the only sign-in method. Permanent installation not authorized.

Permanent installation, 18 Dec 2026, authorized by Elias: the frozen revision 3 (SHA-256 `56395f86…41e3d9`) was executed once through the migration tool; the recorded migration differs from the frozen file only by the final line break. Controls before: fingerprint `797c01db22ed77be5be29cf5815090b2 (590 lines)`, vacancy `d298c7094a4ea8024297754a52a64c36`, vacancy history content `2fb155eecc78782d408be6fb1b2db11b`, one account, one administrator, no candidate records, switch off. After: fingerprint `77f8f9a1eee863f6b874319b590755c4 (609 lines)` — **equal to the hosted rehearsal**; 4 columns, 5 functions, 1 trigger, role `sync_careers_grant_consumer` present, staff direct-use policy and permission removed, replaced functions as listed in the post-check; vacancy and history checksums unchanged, record counts `1,2,0,1,1,0,0,0,0,0,0,0,0,0,0`, same account and administrator, switch `SELECT false`, public feed answering, new backend operations refused to visitors, 0 buckets, 0 scheduler extensions, functions not deployed. The database linter reports the intended staff-only download step as a definer function callable by signed-in users; reviewed design, left unchanged. Schema installation is not production activation; Stage 4.2 not authorized.
