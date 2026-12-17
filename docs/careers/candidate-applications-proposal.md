# Native candidate applications — technical proposal, revision 2

Status (17 Dec 2026): architecture approved by Elias with conditions; this revision incorporates them. **Nothing has been executed.** The first migration is drafted for review in `docs/careers/proposed-applications-migration-a.sql` and has only ever run in an isolated local test database with fictional data.

Launch gate: no real candidate data until the bilingual privacy notice, malware protection, backup strategy and end-to-end security tests are approved.

## 0. Approved decisions

Supabase Edge Functions; Supabase Free for development, Pro before launch; Admin and Editor CV download with mandatory logging; Cloudflare Turnstile; custom server-side request limiting; Resend (subject to its data-processing terms); no candidate accounts; English and Spanish; Netlify, DNS and production untouched; provisional retention 12 / 24 months; fictional data only during development.

## 1. Functional architecture

```text
Browser (Netlify site, unchanged)                    Supabase project
/careers/:slug/apply
  1 start  ── bot token, vacancy, fields ──────────▶ careers-apply (start)
                                                      verify Turnstile, limits, vacancy active + unexpired
  ◀── one-time upload address for ONE random path ──  reserve upload (careers_upload_intents)
  2 upload CV directly ───────────────────────────▶  bucket careers-cv-quarantine (private, 10 MB, PDF/DOCX)
  3 submit ── reservation id + idempotency key ────▶ careers-apply (submit)
                                                      check file size + signature, write records in one transaction,
                                                      queue 2 emails, return reference only
                                                     careers-scan      quarantine -> scanner -> careers-cv (clean only)
                                                     careers-email     send queue, retries, delivery status
                                                     careers-housekeeping  cleanup, retention review list, backups
Portal /admin/applications ── staff session ───────▶ tables through row security (read, notes, status)
  Download CV ─────────────────────────────────────▶ careers-application-file: role check, clean-only, log, 60-second link
```

The site never holds a privileged key; every privileged step runs inside Supabase.

## 2. Candidate application workflow

1. Vacancy page shows "Apply" for native positions or the existing external link.
2. `/careers/:slug/apply` (EN/ES). Fields: first name, last name, email, phone, current location, current or most recent position, LinkedIn (optional), CV (PDF or DOCX, max 10 MB), comments (optional), required privacy-notice acknowledgment and recruitment consent, separate optional talent-pool consent (unticked).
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

## 4. Malware protection

Flow: every CV lands in `careers-cv-quarantine`. Neither bucket has any policy for visitors or staff. `careers-scan` re-checks the file signature, rejects macro-enabled or mismatched files, sends the file to the scanner, and only on a clean verdict copies it to `careers-cv` and marks it released. The database itself refuses to record a file in `careers-cv` unless its status is clean (tested), and the download function only serves clean, released files.

Scanner options (list prices read 17 Dec 2026; I have read their public pages, not their contracts):

| Option | Cost | Notes from the vendor's own pages |
| --- | --- | --- |
| attachmentAV, Medium plan | EUR 49/month, 50,000 requests | Sophos engine; region choice incl. EU and US; self-hosted variant exists |
| Threatless | USD 0 (5 scans/hour) or USD 15/month (50/hour) | ClamAV; states files are scanned in memory and discarded; 10 MB cap; self-hostable |
| AttachmentScanner | from USD 99/month | States files are never shared; region choice |
| Self-hosted ClamAV | hosting for one small always-on server, not priced | No third party sees a CV, but adds a server to run and keep updated |

Recommendation: **attachmentAV Medium** as the default, with Threatless as the low-cost alternative. Neither is a public malware-analysis repository; services of that kind (for example VirusTotal, which shares uploads with its partners) are excluded. Before approval, each vendor's data-processing terms must be checked for: no retention of file content, no sharing, processing region, and a signed agreement. I have not verified those terms.

Failure handling:
- Scanner unreachable or slow: the application stays valid, the CV stays in quarantine as "pending", and the scan is retried on a schedule. After 24 hours without a verdict it becomes "failed" and Admin is alerted in the portal.
- Infected or invalid: status "infected", the file is deleted from quarantine, staff see "document rejected" and may ask the candidate to resend. The file is never downloadable.
- A file is never released on a timeout, an error or an ambiguous answer.

## 5. Email processing

- Resend, called only from `careers-email`. Supabase authentication emails are not used.
- The application transaction only adds two queue rows (`careers_email_outbox`); sending happens afterwards. A sending failure cannot undo an application.
- Duplicate prevention: one row per application and email type is enforced by the database (tested); the same key is passed to the provider as an idempotency key (to be confirmed against Resend's API during the build).
- Retries with increasing delays, up to 6 attempts, then "dead" and visible to Admin.
- Delivery status (sent, delivered, bounced) is recorded from the provider's signed status callbacks.
- The queue holds no address, subject or body (tested); recipients are looked up at send time. The team notification contains only the reference, the position and a portal link. No attachments.
- Team notification address: to be confirmed by you.
- Data-processing terms, from Resend's own pages: a data-processing addendum applies automatically to every account; Resend states it does not sign country-specific agreements; its listed sub-processors are US-based. So candidate names and emails would be processed in the United States; counsel should confirm this is acceptable and that the privacy notice discloses it.

## 6. Database schema (Migration A)

Thirteen new tables, all prefixed `careers_`, all with forced row security and no anonymous privileges.

| Table | Purpose |
| --- | --- |
| `careers_candidates` | Identities: contact fields, `identity_verified` (false until staff confirm), `talent_pool` (false by default), `source`, `source_reference`, `retention_class`, `retention_exception_note`, `retention_until`, `merged_into`, `anonymized_at` |
| `careers_applications` | One row per submission: reference, vacancy, **snapshot of submitted details**, `candidate_id`, `matched_candidate_id`, `match_status`, `repeat_of`, status, language, idempotency key, retention and anonymization dates |
| `careers_application_documents` | CV metadata: bucket, random path, filename, detected type, size, SHA-256, scan status, scan/release/delete dates |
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

Identity and duplicates:
- New email: a candidate is created from the submission, unverified.
- Email already known: **no candidate record is touched.** The application stores its own snapshot with `match_status = 'suggested'` and a pointer to the possible match. Only an Admin can confirm it (it must be the suggested candidate) or reject it; Editors cannot. Tested, including that the existing record is byte-for-byte unchanged before and after.
- Accepting changed details into an established candidate, merging, and marking identity verified are Admin-only.

Rules enforced by triggers: applications can only be created by the application service, only for an active, unexpired vacancy; reference, vacancy, submission date and submitted details are permanent; status, author and timestamps are set server-side.

## 7. Permission matrix (enforced in the database)

| Action | Admin | Editor |
| --- | --- | --- |
| View applications, candidates, notes, history, consent records, email status | Yes | Yes |
| Download a clean CV (always logged) | Yes | Yes |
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
| Create an application or candidate by hand | No | No |
| Edit or delete notes, history, consent records, notice versions | No | No |
| Anonymous visitor: any table, any bucket, any staff function | No access | |

## 8. Storage architecture

- `careers-cv-quarantine` and `careers-cv`: both private, 10 MB limit, PDF and DOCX only, **no storage policies at all**; only the functions can reach them.
- Paths are two random identifiers; the database refuses any other shape (tested), so no name or email can appear in a path.
- Staff download: role check, clean-and-released check, activity entry, then a link valid for 60 seconds.
- Buckets are created with the storage tool after your approval, not by Migration A.

## 9. Privacy and retention

- Provisional periods stored in `careers_retention_settings`: 12 months after vacancy closure; 24 months for separately consented talent-pool candidates. Configurable by Admin, subject to legal review.
- Talent pool is never automatic: the default is false, a declined consent leaves it false (tested), and it changes only by Admin action backed by a consent row.
- Retention exceptions: `retention_class` (recruitment, talent pool, hired, legal hold) plus a note.
- At expiry: listed for Admin confirmation first; then CV deleted from both buckets and the backup, personal fields cleared, erasure ledger written. Notes text can be overwritten by the service only as part of an erasure; the row and its history stay.
- Requests for access, correction, deletion, objection and consent withdrawal are logged and handled by Admin; every step leaves an activity entry.
- Consent rows and notice versions are append-only for everyone, including the service (tested), and are kept as evidence after anonymization because they hold no personal values.
- The final bilingual privacy notice is supplied by you before launch. Not legal advice: counsel should confirm periods, wording and the cross-border processing noted in sections 4 and 5.

## 10. Backup and recovery

What Supabase covers, per its documentation: Pro keeps daily database backups for 7 days; **database backups do not include files stored in Storage**, only their metadata; the Free plan has no automatic backups.

Proposed:
- Database: Supabase Pro daily backups from launch.
- CV files: a nightly job copies newly released clean CVs, encrypted before they leave Supabase, to a separate private bucket at a second provider, with a 35-day lifecycle. The encryption key is held as a function secret with one offline copy in your custody. Provider to be chosen; expected volume is a few GB, not yet priced.
- Integrity: each file's SHA-256 is already recorded, so every restored file can be verified.
- Deleted candidates: an erasure removes the backup copy in the same job; database backups age out in 7 days; after any restore the erasure ledger is re-applied before the system is reopened, so restored data cannot bring erased people back.
- Recovery test: before launch and every six months, restore database and files into a scratch project with fictional data and verify counts and checksums. Results recorded.
- During development on Free: fictional data only, so no backup is required.

## 11. Future Atlas Talent (prepared, not built)

For roughly 1,000–5,000 historical CVs the schema already carries: candidate `source` and `source_reference`, consent `provenance` (`historical_import`), `retention_class`, application `source`, versioned documents with hashes, and stable candidate IDs for later profile, parsing, matching and assessment tables. No import tool, parsing or AI is included. Storage for that volume will exceed the Free plan's 1 GB and fits within Pro.

## 12. Recurring costs (list prices read 17 Dec 2026)

| Item | Development | Production |
| --- | --- | --- |
| Supabase | Free, USD 0 | Pro, from USD 25/month |
| Malware scanning | free tier or trial | EUR 49/month (attachmentAV) or USD 0–15/month (Threatless) |
| Resend | USD 0 (3,000 emails/month, 100/day) | USD 0; USD 20/month above that |
| Cloudflare Turnstile | Free | Free |
| Encrypted CV backup storage | none | small, not yet priced |
| Edge Functions | included (500,000 calls/month on Free) | included (2 million on Pro) |
| Netlify | no change | no change |

Indicative production total: about USD 25 + EUR 49 per month with the recommended scanner.

## 13. Migrations and configuration

| Step | Content | Status |
| --- | --- | --- |
| Migration A | 13 tables, 1 restricted role, 9 functions, triggers, policies, indexes; one configuration row | Drafted, tested in isolation, **awaiting your SQL approval** |
| Migration B | `careers_jobs.application_method`; existing position set to External; URL required only for External; public payload adjusted | Not drafted |
| Migration C | Schedules (needs the database scheduler enabled, which is a Supabase setting change): scan and email retry, cleanup, retention review, backup | Not drafted; frequency is your decision (every 15 minutes = 96 runs/day, or hourly = 24 runs/day; cleanup and backup once a day) |
| Buckets, functions, secrets | Two private buckets, five functions, keys for scanner, email, bot check, backup | After approval |

Migration A changes no existing object. Verified in isolation by fingerprinting the six existing functions, the policies, columns, grants and triggers of the five existing tables, and the existing roles before and after: identical.

## 14. Acceptance test plan

Database (isolated, automated, 26 tests passing against the drafted Migration A; to be repeated as a transactional hosted rehearsal after approval):
- Anonymous: no access to any of the 13 tables; cannot call service functions.
- Signed-in outsider: sees nothing, cannot write.
- Staff cannot create applications or candidates.
- Server-set reference and status; forged values ignored.
- Closed, expired and draft vacancies refuse applications.
- Duplicate idempotency key refused.
- Editor/Admin status rules, including reopening.
- Submitted details and reference immutable; anonymized applications frozen.
- Email match is a suggestion; Admin-only decision; existing candidate unchanged.
- Admin-only candidate changes; history carries field names, not values.
- New candidates unverified and outside the talent pool.
- Notes attributed and append-only; history, consents, notices and erasure ledger append-only even for the service.
- Quarantine rule: nothing recorded in the staff bucket unless clean; staff cannot read paths or hashes; oversize and wrong-type rows refused.
- Limits: counting, raw-value refusal, concurrency, purge.
- Email queue duplicates refused; no address or content columns.
- Data requests Admin-only; retention settings range and role; end-state privileges.

Still to be written with the functions and portal:
- End-to-end apply in English and Spanish at 1440, 390 and 320 px.
- Bot token missing, reused or invalid; each limit; body-size limit.
- File tests: 10 MB + 1 byte, renamed executable, macro-enabled document, empty file, scanner test file (EICAR), scanner outage.
- Staff cannot download before a clean verdict; link expires after 60 seconds; every download logged.
- Email failure does not affect the application; retry, dead state and no duplicate sends.
- Abandoned upload cleanup; retention review; erasure removes file, backup copy and personal fields.
- Restore drill.
- No key or secret in the built site.
- The 56 existing Careers rehearsal assertions still pass.

## 15. Open items

1. Your approval of the Migration A SQL.
2. Scanner choice, after its data-processing terms are checked.
3. Confirmation that US processing by Resend is acceptable.
4. Team notification address.
5. Backup storage provider.
6. Schedule frequency for Migration C.
7. Final bilingual privacy notice and legal review of retention periods.
