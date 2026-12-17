# Native candidate applications — functional and technical proposal

Status: PROPOSAL ONLY (17 Dec 2026). Nothing in this document has been built, migrated, configured or deployed.

Checked before writing: the database has no storage buckets and no candidate tables; the publication trigger `careers_validate_job` currently requires an HTTPS `application_url` for every active vacancy; the public payload always carries `application_url`; one position row exists and must keep working; the site has no privacy notice page; the repository has no Netlify configuration file and no Supabase Edge Functions.

## 1. Functional architecture

```text
Visitor browser (Netlify-hosted site, unchanged)
  /careers/:slug            -> "Apply" button (native) or external link (as today)
  /careers/:slug/apply      -> form, EN/ES, no account
        |  one multipart request + bot-check token
        v
Supabase Edge Function  careers-apply   (only public entry point for candidate data)
  1 verify bot-check token          5 store CV in private bucket (random path)
  2 validate fields (zod)           6 write candidate/application/document/consents/event in one transaction
  3 re-check vacancy active+unexpired 7 queue 2 emails (candidate confirmation, team notification)
  4 validate file bytes and size    8 return application reference only
        |
        v
Private tables (RLS, no anonymous grants)  +  private bucket careers-cv (no policies for anon/authenticated)
        ^
        |  staff session (existing Admin/Editor sign-in)
/admin/applications         -> list, filters, detail, notes, status, history
Supabase Edge Function  careers-application-file -> verifies staff role, logs the download, returns a 60-second signed URL
```

Why Edge Functions inside the existing Supabase project: the requirement to enforce "active, non-expired only", file validation and bot checks server-side needs server code, and you asked to keep Netlify unchanged with no Netlify server rendering. Functions that live in Supabase add no Netlify configuration, and the service-role key stays inside Supabase and never reaches the browser. This is the one new piece of infrastructure the proposal needs; the alternative (Netlify Functions) would change the Netlify setup.

## 2. Candidate application workflow

1. Vacancy page shows "Apply" (native) or the existing external link, depending on the position's application method.
2. `/careers/:slug/apply` loads the vacancy from the existing public feed. If it is missing, paused, closed or expired the form is not shown.
3. Candidate completes: first name, last name, email, phone, current location, current or most recent position, LinkedIn (optional), CV (PDF or DOCX, max 10 MB), comments (optional), required privacy-notice acknowledgment and recruitment consent, separate optional talent-pool consent (unticked by default). Language switch EN/ES for interface, validation messages, confirmation and emails; vacancy text stays in the language it was written in.
4. Browser validates for convenience; the function validates again and is the only authority.
5. On success: confirmation page with the application reference (format `APP-2026-XXXXXXXX`, random, not sequential), confirmation email to the candidate, notification to the recruitment team containing reference, position and a link to the portal — no CV, no attachments, minimal personal data.
6. On failure: a clear message, nothing stored, any uploaded file removed.
7. The response is identical whether or not the email already exists in the database.

## 3. Proposed database schema (additive; all names prefixed `careers_`)

| Table | Purpose | Key columns |
| --- | --- | --- |
| `careers_candidates` | One identity per person | names, email, normalized email (unique), phone, location, current position, LinkedIn, preferred language, `identity_verified` (staff-set), `talent_pool` (false by default), `retention_until`, `anonymized_at` |
| `careers_applications` | One row per candidate per vacancy | `reference` (unique), `job_id` -> `careers_jobs`, `candidate_id`, `status`, language, **snapshot of the submitted details**, comments, `possible_duplicate_of`, `submitted_at`, `retention_until` |
| `careers_application_documents` | CV metadata only | `application_id`, random `storage_path`, original filename, detected type, size, SHA-256, `scan_status`, `deleted_at` |
| `careers_consents` | Append-only consent ledger | `candidate_id`, `application_id`, `purpose` (`recruitment` / `talent_pool`), `granted`, `notice_version`, language, timestamp, `withdrawn_at` recorded as a new row |
| `careers_privacy_notices` | Notice versions | version, language, effective date, content hash |
| `careers_application_notes` | Internal notes, append-only | `application_id`, author, body, timestamp |
| `careers_application_events` | Append-only activity history | submitted, status change, note added, CV downloaded, data request, anonymized |
| `careers_data_requests` | Access / correction / deletion / objection / consent withdrawal | candidate, type, received, due, status, handled by, outcome |
| `careers_retention_settings` | Configurable retention periods | one row, Admin-editable |
| `careers_apply_attempts` | Short-lived counters for request limiting | hashed network address, window, count; purged daily |

Change to an existing table: `careers_jobs.application_method` (`native` default, or `external`). The existing row is backfilled as `external` so it behaves exactly as today.

Multiple applications: unique on (`candidate_id`, `job_id`); the same person can apply to any number of vacancies. A repeat submission to the same vacancy adds a new document version and an event instead of a second application.

Duplicate detection (server-side only, never visible to visitors):
- Match on normalized email -> the application is linked to the existing candidate.
- The submitted details are stored on the application snapshot. The candidate record is **never overwritten automatically**; if details differ, staff see a "submitted details differ" comparison and an Admin chooses what to accept.
- Same phone or same name with a different email -> flagged `possible_duplicate_of` for an Admin to merge or dismiss.
- Because an email address in a form is unverified, a match is labelled "unverified match" until staff confirm it.

Forward compatibility for Atlas Talent (nothing built now): documents are versioned per candidate, `source` on applications allows later historical imports, and candidate IDs are stable keys for future parsed profiles, assessments and analytics tables.

## 4. Storage and security architecture

- Private bucket `careers-cv`, 10 MB bucket limit, allowed types PDF and DOCX only.
- **No storage policies for anonymous or signed-in roles.** Only the two functions (service role, inside Supabase) can write or sign. No listing, no public URLs.
- Path is `<random uuid>/<random uuid>`; the original filename lives only in the database.
- File validation in the function: size, extension, and file signature (PDF header; DOCX as a ZIP containing the Word document part). Macro-enabled or mismatched files are rejected.
- Malware strategy: (a) strict type validation above; (b) files are only ever downloaded as attachments, never rendered inside the portal; (c) each document carries `scan_status`; (d) optional Phase 5 step: send new files to an antivirus scanning service and block download until clean. I have not confirmed that Supabase Storage scans uploads itself, so this proposal assumes it does not. Choosing a scanner is a separate decision with its own cost.
- Bot protection: Cloudflare Turnstile token verified in the function, plus a hidden honeypot field.
- Request limiting: Supabase has no standard built-in limiter for this, so the limit would be a small custom counter (for example 5 submissions per hour per network address, 3 per day per email + vacancy). It is a reasonable safeguard, not a guarantee against a distributed attack; Turnstile carries most of the load. Please confirm you accept that tradeoff.
- Cleanup: if the database write fails the function deletes the file immediately; a once-daily job removes any stored file with no matching document row older than 24 hours.
- Staff downloads: `careers-application-file` checks the caller's role with the existing `careers_role()`, writes a "CV downloaded" event, and returns a URL valid for 60 seconds.
- Existing Careers model untouched: no change to `careers_role()`, the restricted function owners, the public projection, client tables, or their policies. Candidate tables get forced RLS, no anonymous grants, staff read through `careers_role()`, and writes only through validated functions and triggers.
- Secrets (email key, Turnstile secret) are stored as Supabase function secrets, never in the site code.

## 5. Admin and Editor permission matrix

| Action | Admin | Editor |
| --- | --- | --- |
| View applications dashboard, counters, search, filters | Yes | Yes |
| View candidate details and history | Yes | Yes |
| Download CV (logged) — confirmed 17 Dec 2026 | Yes | Yes |
| Add internal notes | Yes | Yes |
| Change status: New, In Review, Shortlisted, Interview | Yes | Yes |
| Change status: Rejected, Hired, Withdrawn | Yes | No |
| Reopen a Rejected / Hired / Withdrawn application | Yes | No |
| Accept changed candidate details; merge duplicates | Yes | No |
| Mark identity verified; change talent-pool status | Yes | No |
| Handle data requests; export, anonymize or delete candidate data | Yes | No |
| Edit retention settings and privacy notice versions | Yes | No |
| Choose application method on a Draft | Yes | Yes |
| Publish with either method / change method after publication | Yes | No |
| Edit or delete notes and history | No one | No one |

All of these are enforced in the database, as with positions. This matrix is a recommendation; tell me if Editors should have less (for example no CV download).

## 6. Integration with existing positions

- New "Application method" control in the position editor: Native form (default for new positions) or External URL.
- Publication rule change in `careers_validate_job`: the HTTPS URL is required **only when the method is External**. Every other publication check (Admin-only publishing, complete descriptions, named-client approval, expiry, confidential-identifier scan, salary rules) is unchanged.
- Public payload gains `application_method`; `application_url` is emitted only for External.
- Structured data for native vacancies points to the on-site application page.

## 7. Privacy and retention recommendations

These are design recommendations, not legal advice; the notice wording and retention periods should be confirmed by your counsel against current Mexican data-protection law, which I have not reviewed for this proposal.

- Privacy notice page in English and Spanish (none exists on the site today), versioned; every consent row stores the version and timestamp shown to the candidate. You supply the approved text.
- Two separate purposes: recruitment for the specific vacancy (required to apply) and future talent pool (optional, off by default, withdrawable).
- Suggested starting retention, all configurable: no talent-pool consent -> 12 months after the vacancy closes; talent-pool consent -> 24 months from last consent, then a renewal request; hired -> application file only as long as the engagement requires.
- At expiry: CV deleted from storage, personal fields anonymized, the application row kept only as an anonymous statistic. First release lists due records for Admin confirmation; automatic execution can follow once you trust it.
- Access, correction, deletion and objection requests are logged in `careers_data_requests` with a due date and handled by Admin from the portal (export a candidate's data, correct fields, anonymize + delete files, withdraw consent). Requests arrive at the existing public email; no candidate self-service account.
- Team emails never contain CVs; logs never contain personal data.

## 8. Email service recommendation

Resend, called from the function, sending from a `sync-talent.io` subdomain (requires DNS records you add once). Supabase authentication emails are not used.
- Free: 3,000 emails per month, 100 per day. Each application sends 2 emails, so about 50 applications per day.
- Pro: USD 20 per month for 50,000 emails, no daily limit.
I have not reviewed Resend's data-processing or compliance terms; please check their documentation before approval, since candidate names and emails pass through it.

## 9. Recurring infrastructure costs (list prices checked 17 Dec 2026)

| Item | Cost |
| --- | --- |
| Email (Resend) | USD 0 up to 3,000/month; USD 20/month above |
| Bot protection (Cloudflare Turnstile) | Free plan, unlimited checks |
| Supabase Free | USD 0, 1 GB file storage, projects pause after a week of inactivity |
| Supabase Pro | From USD 25/month, 100 GB file storage, daily backups kept 7 days |
| Antivirus scanning (optional, Phase 5) | Not priced yet |
| Netlify | No change |

Your project is on the Free plan (confirmed 17 Dec 2026). On Free, 1 GB of file storage is the ceiling for CVs (about 100 files at the 10 MB maximum, more at typical sizes), and the project pauses after a week of inactivity, which would stop the public Careers feed and applications until it is resumed. For a system holding candidate personal data I recommend Pro, mainly for backups and no pausing. Edge Function usage quotas were not checked; expected volume is very low.

## 10. Development phases and effort

| Phase | Content | Estimate |
| --- | --- | --- |
| 1 | Migration A + B, bucket, isolated tests, transactional hosted rehearsal | 1–2 working sessions + your SQL review |
| 2 | `careers-apply` function, validation, storage, limits, bot check; EN/ES form and confirmation page | 2 sessions |
| 3 | Emails (templates EN/ES, sending domain) | 1 session + your DNS records |
| 4 | Portal: applications list, detail, notes, status, history, CV download, application-method control | 2–3 sessions |
| 5 | Privacy workflows, retention job, data requests, optional antivirus | 1–2 sessions |
| 6 | Full acceptance run, your private acceptance checklist | 1 session |

Estimates are rough and assume one approval round per phase.

## 11. Required migrations and configuration (none executed)

- Migration A: new tables, indexes, forced RLS, grants, triggers (status transitions by role, append-only notes/events/consents, reference generation), staff read policies.
- Migration B: `careers_jobs.application_method`, backfill of the existing row to `external`, revised `careers_validate_job` and `careers_public_payload` (owner, search path and grants preserved; any temporary role membership granted and revoked inside the same transaction, as in the earlier repair).
- Migration C: daily cleanup/retention schedule (one run per day).
- Bucket `careers-cv` (private) — created with the storage tool, not SQL.
- Two Edge Functions and their secrets.
- Your side: Resend account + DNS records, Turnstile site, privacy notice text, team notification address.

## 12. Acceptance test plan

Security
- Anonymous role: no select/insert/update/delete on any candidate table; cannot list, read or write the bucket; cannot call the staff download function.
- Signed-in outsider (no role): same denials.
- Function rejects: paused, closed, archived, draft, expired and unknown vacancies; External-method vacancies; missing consent; missing or invalid bot token; over-limit requests.
- File tests: 10 MB + 1 byte, renamed executable as .pdf, macro-enabled document, empty file, wrong declared type.
- Response for an existing email is byte-identical to a new one; no candidate data is ever returned.
- Existing candidate record unchanged after a resubmission with different details.
- Signed URL expires after 60 seconds; every download leaves an event.
- Editor cannot set Rejected/Hired/Withdrawn, merge, anonymize, export, or edit retention; nobody can alter notes or events.
- No service-role key or secret in the built site.
- All 56 existing Careers rehearsal assertions still pass.

Functional
- Apply in English and in Spanish at 1440, 390 and 320 px; confirmation page and reference; both emails received; team email has no attachment.
- Same person applies to two vacancies -> one candidate, two applications.
- Failed submission leaves no row and no file; orphan cleanup removes a planted file.
- Portal: counters, search, filters by position/date/status, detail, notes, status changes with history.
- Native position publishes without a URL; External position still requires one; the existing position is unchanged.
- Consent rows carry notice version and timestamp; talent pool stays off unless ticked; withdrawal and anonymization workflows.
- Existing public Careers pages, administrator sign-in and the rest of the site unchanged.

Test data: fictional only, transactional where possible, removed and counted to zero afterwards.

## 13. Decisions needed from you

1. Server layer: APPROVED 17 Dec 2026 — Supabase Edge Functions; Netlify unchanged.
2. Approve the custom request limit tradeoff.
3. Permission matrix: Editor CV download CONFIRMED 17 Dec 2026 (every download logged). Confirm or adjust the remaining rows.
4. Retention periods and privacy notice text (with counsel).
5. Email service and the notification recipient.
6. Supabase plan: currently FREE (confirmed 17 Dec 2026). Decide whether to move to Pro before candidate data is collected.
7. Antivirus scanning now, later, or not at all.
