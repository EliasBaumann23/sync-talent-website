# Native candidate applications — technical proposal, revision 4

Status (17 Dec 2026): revision 2 approved in principle by Elias; revision 3 recorded his second-round decisions; revision 4 revises malware protection (section 4) after his third-round decision to launch with PDF only and without a paid scanner. **Nothing has been executed, subscribed to, configured or deployed.** Migration A (revision 3) is drafted for his review in `docs/careers/proposed-applications-migration-a.sql` and has only ever run in an isolated local test database with fictional data. The only contact with the hosted Supabase project was one read-only check (section 14).

Companion documents: `docs/careers/applications-infrastructure-review.md` (scanner options and attachmentAV review, Cloudflare R2 backup design, Resend setup instructions) and `docs/careers/proposed-applications-migration-c-schedules.sql` (scheduler draft, for separate approval).

Note (17 Dec 2026): Migration A is now revision 4 after an independent review; see `migration-a-rev4-review.md` and `applications-acceptance-requirements.md`. Where this proposal differs, those prevail. Scope is frozen; this document was not revised.

Launch gate: no real candidate data until the bilingual privacy notice, malware protection, backup strategy and end-to-end security tests are approved, and Supabase is on Pro.

## 0. Approved decisions

Supabase Edge Functions; Supabase Free for development and fictional-data testing, Pro before any real candidate data; Admin and Editor CV download with mandatory logging; Cloudflare Turnstile; custom server-side request limiting; no candidate accounts; English and Spanish; Netlify, DNS, the administrator account and unrelated site functions untouched; provisional retention 12 / 24 months; fictional data only during development.

Decided 17 Dec 2026 (second round):
- Migration A: scope accepted; Elias reviews the complete SQL before authorizing execution.
- Scanner (superseded by the third round below): attachmentAV preferred, subject to technical and contractual verification; no subscription without approval.
- Email: Resend preferred, subject to legal review. Team notifications to `careers@sync-talent.io`; sender `SYNC TALENT Careers <notifications@sync-talent.io>`; reply-to `careers@sync-talent.io`; all three configurable.
- Backups: Cloudflare R2 preferred; daily, encrypted, private, 35-day retention, restricted credentials, weekly integrity check, recovery drill before launch and every six months.
- Schedules: email and scan retries every 15 minutes; upload cleanup hourly; limit-record cleanup, retention check and CV backup daily; backup integrity weekly.
- No migration, paid subscription, external-service change or deployment without explicit approval.

Decided 17 Dec 2026 (third round, malware protection):
- CV uploads restricted to PDF at launch; 10 MB limit and strict server-side validation kept.
- attachmentAV and any other paid scanner: not activated. Affordable private alternatives evaluated in section 4.
- Release rule: strict PDF inspection plus a ClamAV scan run privately in Sync Talent's own Google Cloud account; without a successful scan the CV stays blocked.
- Quarantine and scanning architecture preserved for later integration; quarantine safeguards not weakened without explicit approval.
- Private storage, access controls, download logging, Turnstile and request limiting unchanged.
- The scanner decision does not hold up Migration A, because the database names no provider.
- All other approved decisions unchanged.

## 1. Functional architecture

```text
Browser (Netlify site, unchanged)                    Supabase project
/careers/:slug/apply
  1 start  ── bot token, vacancy, fields ──────────▶ careers-apply (start)
                                                      verify Turnstile, limits, vacancy active + unexpired
  ◀── one-time upload address for ONE random path ──  reserve upload (careers_upload_intents)
  2 upload CV directly ───────────────────────────▶  bucket careers-cv-quarantine (private, 10 MB, PDF only)
  3 submit ── reservation id + idempotency key ────▶ careers-apply (submit)
                                                      check file size + signature, write records in one transaction,
                                                      queue 2 emails, return reference only
                                                     careers-scan      quarantine -> check -> careers-cv (clean only)
                                                     careers-email     send queue, retries, delivery status
                                                     careers-housekeeping  cleanup, retention review list, backups
Portal /admin/applications ── staff session ───────▶ tables through row security (read, notes, status)
  Download CV ─────────────────────────────────────▶ careers-application-file: role check, clean-only, log, 60-second link
```

The site never holds a privileged key; every privileged step runs inside Supabase.

## 2. Candidate application workflow

1. Vacancy page shows "Apply" for native positions or the existing external link.
2. `/careers/:slug/apply` (EN/ES). Fields: first name, last name, email, phone, current location, current or most recent position, LinkedIn (optional), CV (PDF only, max 10 MB), comments (optional), required privacy-notice acknowledgment and recruitment consent, separate optional talent-pool consent (unticked).
3. Submission succeeds once the records are committed. The candidate sees the confirmation page and reference (`APP-2026-XXXXXXXXXX`, random) regardless of what happens to the emails or the scan afterwards.
4. The response is identical whether or not the email is already known. A repeat submission receives its own new reference, so nothing about earlier applications is revealed.
5. Staff see the application immediately; the CV shows "being checked" until it passes scanning.

## 3. Request limiting and abuse protection

- Bot token (Turnstile) verified server-side on `start`; each token is single-use.
- Limits are counted in the database with one atomic statement per hit (`careers_apply_limit_hit`), so parallel requests cannot slip past the counter. Verified in isolation: 40 parallel hits against a limit of 25 gave exactly 25 allowed and 15 refused.
- Several independent keys, never the network address alone: network address, email, email + vacancy, vacancy, and a global daily ceiling that protects storage. Proposed starting values (configurable in the function): 5/hour per address, 3/day per email + vacancy, 10/day per email, 200 upload reservations/day overall.
- Keys are keyed hashes. The table refuses anything that is not a hash, so no raw address or email can be stored there (tested).
- Nothing the browser sends can change a limit: the vacancy, the file path, the reference, the status and the timestamps are all set server-side.
- Duplicate submissions: a browser-generated idempotency key is unique in the database; a replay cannot create a second application.
- Request size: the function accepts only a small JSON body; the file goes straight to the quarantine bucket, which enforces 10 MB and the two file types. One upload reservation maps to exactly one random path.
- Storage abuse: reservations expire; unfinished or unclaimed uploads are deleted by housekeeping; the global ceiling stops a flood.
- Expired limit records are purged by `careers_apply_limits_purge` (tested), scheduled daily.
- Honest limitation: a determined distributed attacker can still consume the daily ceiling, which would temporarily stop new applications rather than fill storage. That is the intended failure mode.

## 4. Malware protection (revised 17 Dec 2026: proportionate launch without a paid scanner)

Context: two internal users, about 20 searches a year. The server never opens or runs a CV; the risk is to the two people who open it, and to clients who receive a CV forwarded by them.

### 4.1 What does not change

- Every CV lands in `careers-cv-quarantine`. Neither bucket has any policy for visitors or staff.
- A file reaches the staff bucket `careers-cv` only with the status clean and a release date. A verdict is final. A failed check can only be queued again, never released. A download needs a single-use logged grant, which can exist only for a clean, released, undeleted file. All of this is enforced in the database for everyone, including the service (tested).
- Staff cannot write document records and cannot see paths or hashes.
- Turnstile, request limiting, private storage, access controls and download logging are unchanged.
- Bounded retries and escalation are unchanged: 15 min, 30 min, 1 h, 2 h, 4 h, 8 h; after the sixth attempt the status becomes failed, the file stays blocked and the Admin is alerted; never more than 12 attempts.

### 4.2 What changes

1. **PDF only.** The form, the function, both buckets (accepted type `application/pdf` only) and the database (Migration A revision 3 refuses any other type) accept PDF and nothing else, up to 10 MB. Allowing another format later needs a new migration and your approval.
2. **No paid scanner at launch.** The scan is done by ClamAV run privately (4.6). attachmentAV is not subscribed to. Its review is kept (companion document, section A) for later.
3. **The step that decides "clean" is replaceable.** The database stores only the verdict and the name of the check that produced it; it names no provider. Migration A therefore does not depend on the scanner decision.
4. **Every release records which check cleared the file**, and that record cannot be altered afterwards. If a scanner is added later, files released before it are identifiable and can be re-checked; a file found bad later is blocked by deleting it, which the database makes irreversible.

### 4.3 First layer at launch: strict PDF inspection

`careers-scan` would read the quarantined file and release it only if all of the following hold. Anything it cannot fully read is refused.

| Check | Purpose |
| --- | --- |
| Extension `.pdf`, declared type `application/pdf`, 1 byte to 10 MB | Basic allowlist |
| File begins with the PDF header at the first byte and ends with the PDF end marker | Blocks renamed files and files that are valid in two formats at once |
| The whole file can be read by a strict PDF reader, including compressed internal sections and disguised names | Active content cannot hide in parts a simple text search would miss |
| Not password-protected or encrypted | Content that cannot be inspected is not accepted |
| No JavaScript | The main carrier of malicious PDFs |
| No automatic actions on opening or closing, other than going to a page | Prevents anything running when the file opens |
| No commands that start programs, submit or import data, or open other files | Same |
| No embedded files or attachments | A PDF can carry any other file inside it |
| No XFA forms, multimedia, 3D or Flash content | Historic exploit carriers with no use in a CV |
| At least one page, and a page limit (proposed 50, configurable) | Sanity check |

Ordinary web links stay allowed (LinkedIn, portfolio).

A refused file: status infected, deleted from quarantine, staff see "document rejected", and the candidate is told on the form, in English or Spanish, to save the CV as a standard PDF without password, attachments or forms and upload again. A CV with a fillable form or an attachment would be refused even if harmless; that is the accepted cost.

Why refuse rather than repair: rewriting a candidate's PDF to strip content can damage the document and makes our own code process hostile input more deeply. Refusing is simpler and the candidate can export again. The OWASP file-upload guidance names exactly these constructs (JavaScript, launch actions, embedded files) as what extension and signature checks miss.

Not yet proven: that a 10 MB PDF can be inspected within the Edge Function limits (256 MB memory, 2 seconds of processor time). This is measured in the build phase. If the inspection cannot finish, the file stays blocked; it is never released by default.

### 4.4 Operating without a dedicated virus scanner: what that means

| Risk | With strict PDF inspection only | With a signature scanner added |
| --- | --- | --- |
| PDF with scripts, auto-run actions, embedded files | Refused | Caught only if the specific file is already known to the scanner |
| Renamed executable, Word macro file, two-formats-in-one file | Refused (PDF only, strict header) | Usually caught |
| Known malicious PDF exploiting a flaw in the PDF reader through a malformed font or image | **Not detected** | Detected if a signature exists |
| New, unknown exploit of the PDF reader | Not detected | Not detected either |
| Link inside the CV leading to a harmful or phishing page | Not detected | Generally not detected either |
| Independent second opinion; a "yes" to "are uploads virus-scanned?" in a client or audit questionnaire | No | Yes |
| CV content sent to a third party | Never | Yes (attachmentAV, Threatless) or no (self-hosted) |

Assessment: for PDF-only intake, the inspection removes the constructs most malicious PDFs depend on, which a signature scanner does not do. What is given up is detection of known reader exploits and the ability to state that files are virus-scanned. With two users on maintained devices this residual risk is modest, but it is not zero.

Measures on the staff side that cover most of the gap at no cost (operating rules, not software I can enforce):
- Read CVs in the browser, not in a desktop PDF program. The portal would show the CV in its own viewer, which draws the pages and runs nothing contained in the file. Opening it is logged like a download.
- Keep the operating system's built-in protection switched on (Microsoft Defender on Windows, the built-in protection on macOS): it checks a downloaded file when it is saved or opened. That is signature scanning at the point of use.
- Keep the browser and any PDF program updated; if Adobe Acrobat is used, switch off JavaScript in its settings.
- Before forwarding a CV to a client, forward the copy from the portal, not one received by email.

### 4.5 Private scanner alternatives (none activated; details in the companion document, section A2)

| Option | Monthly fee | Engine | Who receives the CV | Operational effort | View |
| --- | --- | --- | --- | --- | --- |
| Strict PDF inspection only | USD 0 | Our own checks | Nobody | None | Chosen as first layer |
| Threatless, hosted, free plan | USD 0 (5 scans an hour); USD 15 for 50 an hour | ClamAV | Threatless | Low | Not for real candidate data today: its published legal notice does not yet name the operating company, and the hosting country is not stated |
| ClamAV run privately, started on demand (for example Google Cloud Run) | Expected USD 0 at this volume (inside the free allowance); not tested | ClamAV | Nobody outside your own cloud account | Medium: a Google Cloud account with billing, a container to keep updated, about a minute's wait per scan | Chosen as second layer (17 Dec 2026); not yet created |
| ClamAV on a small always-on server | About USD 5 to 15 | ClamAV | Nobody | High: a server with at least 3 to 4 GB of memory to patch and monitor | Not proportionate |
| attachmentAV | EUR 49 | Sophos | attachmentAV (Europe by default) | Low | Deferred; commercial engine |

ClamAV is a signature engine: a clean result means only that no known signature matched. It is generally regarded as weaker on malicious documents than commercial engines (my assessment, not measured here), so it adds a second opinion rather than replacing the inspection. Public malware-analysis repositories remain excluded.

### 4.6 Decision taken, and when to revisit

Decided by Elias, 17 Dec 2026: **two layers at launch.** A CV is released to staff only after it passes the strict PDF inspection (4.3) **and** a ClamAV scan run privately in a Google Cloud account owned by Sync Talent, started per scan. No paid scanner. This keeps the earlier rule intact: a CV stays quarantined until a scan succeeds.

- Order: inspection first (a refused file is never sent to the scanner), then ClamAV. Only "inspection passed and no signature matched" gives clean; the recorded check name carries both, for example `pdf-structure-v1+clamav`.
- ClamAV unreachable, slow, starting up or returning an error: the CV stays in quarantine as pending and follows the retry and escalation rules in 4.1. It is never released on inspection alone.
- A signature match: status infected, file deleted, staff see "document rejected".
- The scanner accepts requests only from `careers-scan`, authenticated with a shared secret; it keeps no copy of the file and logs no file names or contents.
- Nothing has been created. It needs a Google Cloud account with billing that only you can open, a region choice, and your approval before activation. Expected fee USD 0 at this volume (not tested). Upkeep: the container is rebuilt periodically; signatures are refreshed at each start.
- Development with fictional files can proceed with the inspection and the standard harmless scanner test file before the Google Cloud part exists.

Proposed points at which a commercial scanner replaces or joins ClamAV (each is a configuration step, no database change):
- before any format other than PDF is accepted;
- before historical CVs are imported (a one-month subscription would cover a bulk import);
- if a client, auditor or counsel requires virus scanning;
- if application volume grows well beyond the current scale;
- after any security incident involving a candidate document.

## 5. Email processing

- Resend, called only from `careers-email`. Supabase authentication emails are not used.
- Addresses are settings, not code: sender `SYNC TALENT Careers <notifications@sync-talent.io>`, reply-to `careers@sync-talent.io`, team notifications to `careers@sync-talent.io`, plus the portal address used in the link.
- The application transaction only adds two queue rows (`careers_email_outbox`); sending happens afterwards. A sending failure cannot undo an application.
- Duplicate prevention: one row per application and email type (tested), and the same key is sent to Resend as its idempotency key, which Resend honours for 24 hours according to its documentation.
- Retries: 15 min, 30 min, 1 h, 2 h, 4 h, 8 h (six attempts, about 16 hours, inside Resend's 24-hour window), then "dead" and visible to Admin. The database refuses more than 12 attempts.
- Delivery status (sent, delivered, bounced) is recorded from Resend's signed status callbacks.
- The queue holds no address, subject or body (tested); recipients are looked up at send time.
- Team notification content: reference, position title, submission time and a link to the signed-in portal. No name, email, phone, CV or attachment.
- Candidate confirmation content: greeting, position title, reference, what happens next, privacy-notice link. No attachment.
- Setup instructions and the data-processing points for counsel are in the companion document, section C.

## 6. Database schema (Migration A)

Fifteen new tables, all prefixed `careers_`, all with forced row security and no anonymous privileges.

| Table | Purpose |
| --- | --- |
| `careers_candidates` | Identities: contact fields, `identity_verified` (false until staff confirm), `talent_pool` (false by default), `source`, `source_reference`, `retention_class`, `retention_exception_note`, `retention_until`, `merged_into`, `anonymized_at` |
| `careers_applications` | One row per submission: reference, vacancy, **snapshot of submitted details**, `candidate_id`, `matched_candidate_id`, `match_status`, `repeat_of`, status, language, idempotency key, retention and anonymization dates |
| `careers_application_documents` | CV metadata: bucket, random path, filename, detected type, size, SHA-256, scan status, attempts (max 12), next attempt, last error code, scan/release/delete dates, backup markers |
| `careers_consents` | Append-only ledger: purpose, granted / declined / withdrawn, notice version, language, provenance, timestamp |
| `careers_privacy_notices` | Append-only notice versions per language with content hash |
| `careers_application_notes` | Internal notes, append-only |
| `careers_application_events` | Activity history, append-only, field names only (no personal values) |
| `careers_data_requests` | Access, correction, deletion, objection, consent-withdrawal requests |
| `careers_erasure_log` | Ledger of erasures, re-applied after any restore |
| `careers_retention_settings` | One row: 12 and 24 months, Admin-editable, range-checked |
| `careers_email_outbox` | Email queue and delivery status |
| `careers_apply_limits` | Request-limit counters (hashed keys only) |
| `careers_upload_intents` | Upload reservations for cleanup |
| `careers_download_grants` | Single-use CV download grants: creating one is the logged authorization, using it is the logged delivery |
| `careers_job_runs` | Run register for scheduled processes: one running instance per process, history for monitoring |

Identity and duplicates:
- New email: a candidate is created from the submission, unverified.
- Email already known: **no candidate record is touched.** The application stores its own snapshot with `match_status = 'suggested'` and a pointer to the possible match. Only an Admin can confirm it (it must be the suggested candidate) or reject it; Editors cannot. Tested, including that the existing record is byte-for-byte unchanged before and after.
- Accepting changed details into an established candidate, merging, and marking identity verified are Admin-only.

Rules enforced by triggers: applications can only be created by the application service, only for an active, unexpired vacancy; reference, vacancy, submission date and submitted details are permanent; status, author and timestamps are set server-side.

Added in revision 2 of the SQL: scan verdicts are final and attempts only grow; one live CV per application; email and scan attempts capped at 12; download grants limited to clean, released files and active staff, valid at most 5 minutes and usable once; scheduled-process lock that releases itself if a run crashes.

Changed in revision 3 of the SQL (four lines, nothing else): only `pdf` is accepted as a document type; a clean verdict must name the check that produced it; that name cannot change once the verdict is clean; header comment. The schema names no scanning provider. Tested: 32 + 12 tests pass on the hosted-like database, existing objects fingerprint-identical.

Failure recovery and duplicates: the browser's idempotency key is unique on both the upload reservation and the application, so a double click or a retry cannot create two applications or two files. The application, document, consent rows and both email queue rows are written in one transaction; if it fails, nothing is recorded and the orphan file is removed by the hourly cleanup. If the file is missing or the wrong size at submission, the submission is refused.

## 7. Permission matrix (enforced in the database)

| Action | Admin | Editor |
| --- | --- | --- |
| View applications, candidates, notes, history, consent records, email status | Yes | Yes |
| Download a clean CV (authorization and delivery both logged) | Yes | Yes |
| Download a CV that has not passed scanning | No | No |
| See where a file is stored or its hash | No | No |
| Add internal notes | Yes | Yes |
| Move between New, In Review, Shortlisted, Interview | Yes | Yes |
| Set or reopen Rejected, Hired, Withdrawn | Yes | No |
| Confirm or reject a suggested candidate match; merge | Yes | No |
| Change candidate information; mark identity verified; talent-pool status | Yes | No |
| Record a consent withdrawal | Yes | No |
| View and handle data requests; view erasure ledger | Yes | No |
| Edit retention periods; add privacy notice versions | Yes | No |
| See the download-grant register and scheduled-process runs | Yes | No |
| Change a scan result, release a file, create or alter a download grant | No | No |
| Create an application or candidate by hand | No | No |
| Edit or delete notes, history, consent records, notice versions | No | No |
| Anonymous visitor: any table, any bucket, any staff function | No access | |

## 8. Storage architecture

- `careers-cv-quarantine` and `careers-cv`: both private, 10 MB limit, PDF only, **no storage policies at all**; only the functions can reach them.
- Paths are two random identifiers; the database refuses any other shape (tested), so no name or email can appear in a path.
- Staff download, two steps: (1) the function checks the staff role and creates a single-use grant, which the database accepts only for a clean, released file and records as "download authorized"; (2) the browser redeems the grant once, which the database records as "download started", and receives a link valid for 60 seconds. What can be recorded is that delivery began, not that the browser finished saving the file.
- Buckets are created with the storage tool after your approval, not by Migration A.

## 9. Privacy and retention

- Provisional periods stored in `careers_retention_settings`: 12 months after vacancy closure; 24 months for separately consented talent-pool candidates. Configurable by Admin, subject to legal review.
- Talent pool is never automatic: the default is false, a declined consent leaves it false (tested), and it changes only by Admin action backed by a consent row.
- Retention exceptions: `retention_class` (recruitment, talent pool, hired, legal hold) plus a note.
- At expiry: listed for Admin confirmation first; then CV deleted from both buckets and the backup, personal fields cleared, erasure ledger written. Notes text can be overwritten by the service only as part of an erasure; the row and its history stay.
- Requests for access, correction, deletion, objection and consent withdrawal are logged and handled by Admin; every step leaves an activity entry.
- Consent rows and notice versions are append-only for everyone, including the service (tested), and are kept as evidence after anonymization because they hold no personal values.
- The final bilingual privacy notice is supplied by you before launch. Not legal advice: counsel should confirm periods, wording and the cross-border processing noted in sections 4 and 5.

Erasure, in this order, by one Admin-only function, each step repeatable if interrupted:
1. Cancel unsent emails for the application.
2. Delete the CV from both Supabase buckets and mark the document deleted.
3. Delete the encrypted backup copy in R2 and mark it removed.
4. Clear the personal fields of the application; clear the candidate too if no other application remains; overwrite note text; clear the provider message id on email records.
5. Write the erasure ledger entry in the database and a copy (identifiers only) in R2.
6. Activity entries record each step. They never held personal values.

What erasure cannot reach immediately, and how it ends: Supabase database backups (7 days on Pro), the daily encrypted database export in R2 if you approve it (35 days), and Resend's own email log (30 days on all plans, per its documentation). The privacy notice should state these periods. Function logs are written without personal values by design; this is part of the acceptance tests.

Consistency rules: withdrawing talent-pool consent sets talent pool to false, returns the retention class to recruitment and recalculates the retention date; a legal hold suspends automatic retention and requires a note; consent rows remain as evidence because they hold no personal values.

## 10. Backup and recovery

What Supabase covers, per its documentation: Pro keeps daily database backups for 7 days; **database backups do not include files stored in Storage**; the Free plan has no automatic backups.

Proposed (design, cost and setup steps in the companion document, section B):
- Database: Supabase Pro daily backups from launch.
- CV files: a daily job copies each newly released clean CV to a private Cloudflare R2 bucket, encrypted inside Supabase before it leaves. The key is a function secret with one offline copy in your custody; Cloudflare never holds it.
- Retention: a CV's backup copy exists as long as the CV legitimately exists and is deleted the same day the CV is erased. A CV lost or damaged in Supabase by mistake therefore stays recoverable. The 35-day period applies to the dated items: the daily manifest and, if you approve it, a daily encrypted export of the candidate tables.
- Integrity: weekly, a sample of backup copies (all of them while volumes are small) is downloaded, decrypted and compared with the recorded SHA-256; the count of copies is compared with the count of live clean CVs. Result recorded in the run register and shown to Admin.
- Erased candidates cannot come back: the erasure ledger is also stored in R2, outside the database, so it survives a database restore to an earlier date. The recovery procedure applies the ledger before the restored system is opened to staff, and files are restored only for documents that are still live after that step.
- Recovery drill: before launch and every six months, into a scratch project with fictional data; counts, checksums and the erasure step verified; result recorded.
- During development on Free: fictional data only, so no backup is required.

## 11. Future Atlas Talent (prepared, not built)

For roughly 1,000–5,000 historical CVs the schema already carries: candidate `source` and `source_reference`, consent `provenance` (`historical_import`), `retention_class`, application `source`, versioned documents with hashes, and stable candidate IDs for later profile, parsing, matching and assessment tables. No import tool, parsing or AI is included. Storage for that volume will exceed the Free plan's 1 GB and fits within Pro.

## 12. Recurring costs (list prices read 17 Dec 2026)

| Item | Development | Production |
| --- | --- | --- |
| Supabase | Free, USD 0 | Pro, from USD 25/month |
| Malware protection: strict PDF inspection plus private ClamAV on Google Cloud | USD 0 | USD 0 expected (inside the free allowance; billing account required; not tested) |
| attachmentAV (deferred, not subscribed) | not used | EUR 49/month if added later |
| Resend | USD 0 (3,000 emails/month, 100/day) | USD 0; USD 20/month above that |
| Cloudflare R2 | not needed | USD 0 expected; under USD 1/month even at 50 GB |
| Cloudflare Turnstile | Free | Free |
| Edge Functions and scheduled runs | included | included (about 6,600 scheduled runs/month) |
| Netlify | no change | no change |

Indicative production total: about **USD 25 per month** (Supabase Pro). Adding attachmentAV later would add EUR 49 per month. R2 requires a payment method on the Cloudflare account even when usage stays inside the free allowance (10 GB stored, 1 million write and 10 million read operations a month). R2's storage price rises from USD 0.015 to USD 0.0185 per GB-month for subscriptions starting on or after 1 January 2027. Taxes and currency conversion not included.

## 13. Migrations and configuration

| Step | Content | Status |
| --- | --- | --- |
| Migration A, revision 3 | 15 tables, 1 restricted role, 13 functions, triggers, policies, indexes; one configuration row | Drafted, tested in isolation, **awaiting your review and SQL approval** |
| Migration B | `careers_jobs.application_method`; existing position set to External; URL required only for External; public payload adjusted | Not drafted |
| Migration C | Schedules. Needs two database extensions switched on (scheduler and outbound requests: both available on your project, neither installed, checked read-only today) and two stored secrets | Draft for separate approval: `proposed-applications-migration-c-schedules.sql`. Not runnable until the functions exist |
| Buckets, functions, secrets | Two private buckets (none exist today), six functions, keys for scanner, email, bot check and backup | After approval |

Schedule (UTC), each run taking the lock in `careers_job_runs` first, working in small batches, and recording its result:

| Process | Frequency | Bound |
| --- | --- | --- |
| Email retries | every 15 minutes | 6 automatic attempts per email, 12 absolute |
| Scan retries | every 15 minutes | 6 automatic attempts per file, 12 absolute, then Admin alert |
| Incomplete-upload cleanup | hourly | only reservations past expiry |
| Expired limit records | daily | delete by expiry date |
| Retention check | daily | produces a list for Admin confirmation; deletes nothing by itself |
| CV backup | daily | only files not yet copied |
| Backup integrity | weekly | read-only |

Every process is safe to run twice (it selects only work still outstanding), cannot overlap itself (lock), frees its lock after a crash (lock expiry), and is visible to Admin (run register). A portal warning appears when a process has not succeeded within twice its interval.

Migration A changes no existing object. Verified in isolation by fingerprinting the six existing functions, the policies, columns, grants and triggers of the five existing tables, and the existing roles and memberships before and after: identical.

## 14. Security and acceptance test plan

The first Careers migration passed in a plain PostgreSQL and then failed on hosted Supabase. Two differences caused that class of problem, and both are now part of the test setup:
1. On hosted Supabase the migration runs as a database user that is **not** a superuser. The isolated database now runs every migration as such a user. It reproduces the original hosted defect (the same two "no privileges were granted" warnings on the first migration).
2. Hosted Supabase gives anonymous and signed-in users full rights on every new table and function in the public schema by default. The isolated database now carries the same defaults, so the tests prove that Migration A's explicit revokes actually neutralise them. Migration A also refuses to commit if any anonymous table, column or function privilege remains.

Four layers, in order:

| Layer | What it proves | Status |
| --- | --- | --- |
| 1. Hosted-like isolated database | Rules, roles, limits, quarantine, grants, locks | 32 new tests + 12 earlier tests pass; existing objects fingerprint-identical; second run refused on name collision |
| 2. Hosted read-only pre-flight | The hosted project matches the assumptions | Done 17 Dec 2026, nothing written: PostgreSQL 17.12 (same as the test database); the five existing tables, six functions and three restricted roles as expected; no existing table, function or role uses any of the new names; the role check is callable by the service; the default privileges described above are present; no storage buckets exist; scheduler extensions available but not installed |
| 3. Hosted transactional rehearsal | Migration A and the full assertion set inside one transaction that is rolled back, with visitor, staff and service identities simulated exactly as in the earlier 56-assertion rehearsal | After your SQL approval, before the real run. Leaves nothing behind |
| 4. Hosted post-execution checks | Through the real public interface with the public key: each of the 15 tables and each service function refuses anonymous access; the 56 existing Careers assertions still pass; existing-object fingerprint unchanged | After the real run |

Your security points and where each is verified:

| Point | Mechanism | Evidence so far | Still to verify on hosted |
| --- | --- | --- | --- |
| Restricted owners, no surplus privilege | One new elevated function, owned by a no-login role whose only right is to add activity rows; temporary membership removed in the same transaction | Tests 26, 32 | Layers 3 and 4 |
| Elevated functions and row security work on hosted | Same pattern as the repaired role check; no dependency on the `auth` schema | Layers 1 and 2 | Layer 3 |
| Visitors cannot reach candidate data or documents | No anonymous privilege on any table, column or function; buckets without policies | Tests 1, 2, 32 | Layer 4; bucket checks when buckets exist |
| Staff cannot bypass quarantine | No staff write on documents; verdicts final; grants only for clean released files | Tests 18, 27, 29 | Layer 3; end-to-end with the scanner |
| Download authorization and delivery logged separately | Grant creation and single use each write an activity entry naming the staff member | Test 29 | End-to-end with the function |
| Consent, retention, erasure consistent | Section 9 rules; append-only consent and ledger | Tests 16, 24, 25 | Function-level tests |
| Erasure covers documents, notes, email records, logs, backups | Section 9 procedure; ledger copy outside the database | Design; tests 14, 25 | Function-level tests and the recovery drill |
| Reliable creation, storage and duplicates | Idempotency keys, one live CV, single transaction, hourly cleanup | Tests 7, 28 | End-to-end failure injection |
| Scheduled processes bounded and single-instance | Run register lock, attempt ceilings | Tests 27, 30, 31 (20 parallel starts gave exactly one run) | With the scheduler, after Migration C |

Still to be written with the functions and portal:
- End-to-end apply in English and Spanish at 1440, 390 and 320 px.
- Bot token missing, reused or invalid; each limit; body-size limit.
- File tests: 10 MB + 1 byte, renamed executable, Word document, PDF with JavaScript, PDF with an embedded file, PDF with an automatic action, password-protected PDF, PDF hidden behind leading bytes, empty file, the standard harmless scanner test file (EICAR), scanner outage, scanner quota exhausted, scanner "no result".
- Staff cannot download before a clean verdict; grant single use and expiry; link expiry after 60 seconds; both log entries present.
- Email failure does not affect the application; retry, dead state, no duplicate sends; team email contains no personal data.
- Abandoned upload cleanup; retention list; erasure removes file, backup copy and personal fields and writes both ledger copies.
- Backup: encrypt, copy, verify, restore; restore of a state older than an erasure does not bring the person back.
- Function logs contain no personal values; no key or secret in the built site.
- Limits of what I can test: signed-in staff flows through the real sign-in still need your session or a temporary test account, as in the earlier acceptance round.

## 15. Remaining decisions and external account setup

Decisions:
1. Approval of the Migration A SQL (revision 3) after your review. It differs from revision 2 in four lines, listed in section 6.
2. Private ClamAV scanner: Google Cloud region, and approval to create it once you have opened the account. (Decided: two layers, inspection plus private ClamAV.)
3. Resend: counsel's view on processing in the United States; whether to keep the sender on the main domain as you specified or use a subdomain as Resend recommends; sending region.
4. Cloudflare R2: storage jurisdiction (European Union, United States, or a best-effort regional preference); whether to add the daily encrypted export of the candidate tables with 35-day retention.
5. Approval of the scheduler configuration (Migration C) once the functions exist.
6. Final bilingual privacy notice and legal review of the retention periods, including the periods in section 9.

Accounts and items only you can create (none created, nothing requested yet):
- Google Cloud account with billing enabled, for the private ClamAV scanner.
- Resend account, verified domain (DNS records at your DNS host, GoDaddy), a sending-only access key and a callback signing secret.
- Google Workspace: the shared `careers@sync-talent.io` mailbox; `notifications@sync-talent.io` as an address or alias.
- Cloudflare account with R2 enabled, one private bucket, one access key limited to that bucket.
- Cloudflare Turnstile site key and secret.
- Backup encryption key: generated at setup; you keep the offline copy.
- Supabase: upgrade to Pro before launch; switch on the two scheduler extensions when Migration C is approved.
