# Candidate applications: remaining work to launch, as one package

Prepared 21 Dec 2026 after the scanner qualification. A plan only: nothing in it is built, deployed or authorized.
Principle: Lovable builds and tests everything locally first, then Elias gives **one** authorization and runs **two**
scripts (one in PowerShell, one in Cloud Shell); Lovable runs the acceptance tests and reports once.

## 1. What is still to build (Package 5, local only, no hosted change)

| Part | Content | Depends on Elias |
| --- | --- | --- |
| 5.1 Staff CV download (Stage 4.3) | Function `careers-download`: grant issued to the signed-in staff member, used once with the same session, file streamed, every authorization and download in the history. Download button in the application screen. The database side exists since Migration C | Nothing |
| 5.2 Form connected to `careers-apply` | Context, Turnstile widget, upload to the signed address, finalization, the two extra refusal messages. Unreachable while the native switch is off | Turnstile site key (public value) |
| 5.3 Erasure and retention service | Removes a document from both buckets before anonymizing; retention checks; runs under the existing job lock | Nothing |
| 5.4 Schedules | Scanner poll every 15 minutes (existing job); housekeeping tasks hourly and daily. Preferred: two further Cloud Scheduler jobs calling `careers-housekeeping` with its secret (3 jobs are free per billing account by list price), which avoids a database migration. Fallback: the drafted `pg_cron` migration, which needs its own rehearsal | Nothing to build; activation is his decision |
| 5.5 Email | Candidate confirmation and team notification through a queue; a failed email never invalidates an application. Built and tested against a stand-in | Resend account, DNS records, legal review of its terms, the careers@ mailbox |
| 5.6 CV backup copies | Daily encrypted copy, 35 days, weekly integrity check, recovery drill; erased candidates never return | Cloudflare R2 account (payment method required), approval |
| 5.7 Privacy notice | Route and version record exist; the text is inserted when supplied | Approved bilingual text |

5.1 to 5.4 need no external account and can start at once. 5.5 to 5.7 are built to the point where only his input is
missing. Deliverable: one package with source, tests, `supabase-deploy.ps1` extended to the new function, a
Cloud Shell script for the two housekeeping jobs (created paused), and the acceptance script of section 3.

## 2. Decision needed before the hosted acceptance run: where fictional applications are created

The application history cannot be deleted, by design. Two ways:

| | A. In the production project, clearly fictional | B. In a second, separate Supabase project |
| --- | --- | --- |
| Owner effort | None beyond the authorization | About an hour: new project, four migrations, three functions, seven settings, the scanner pointed at it and back |
| Tests the real installation | Yes, the deployed functions, buckets and scanner themselves | No; production gets only a short smoke test afterwards |
| What stays behind | A fictional vacancy (archived) and anonymized fictional applications with their history; no personal data, no files | Nothing in production |
| Cost | USD 0 | USD 0 if a second free project is available on the account (not verified) |

Recommended: **A**. Every test record carries a fictional name at `example.invalid`, is erased through the real erasure
path at the end (which is itself one of the tests), and the leftover rows are listed in the report. It also needs the
native switch on for the duration of the run, on a vacancy that is never published.

## 3. The consolidated hosted acceptance run (Package 6)

One authorization covers: deploying Package 5, a fictional unpublished native vacancy, the native switch on during the
run and off again afterwards (two small rehearsed migrations), three temporary sign-in-blocked staff accounts, and the
writes listed by the script before it starts. It closes, with fictional data only:

1. T3 to T6: housekeeping with its secret, context and start with a real Turnstile token, upload to the real bucket,
   finalize, duplicate and concurrent finalization, erase.
2. Scanner end to end: a clean CV released; an active-content CV and an EICAR file blocked for good; lease expiry, late
   result refused, interrupted release recovered; the 150 s limit; the 120 s link expiry.
3. Staff: Admin and Editor download a released CV, an outsider cannot, a grant works once (39, C12).
4. The open halves of the 11 partial groups, B17 and D11, and scheduler concurrency (20, 30).
5. Measurements still missing: container cold start, container memory from Cloud Monitoring, billed seconds from the
   billing report after 48 hours.
6. Rollback once: the saved functions redeployed and the current ones restored.
7. Baseline afterwards: fingerprint, switch off, buckets empty, temporary accounts deleted, Scheduler paused.

## 4. Activation, each a separate decision by Elias

1. Supabase Pro (from USD 25 a month, unapproved) and what follows the Google Free Trial.
2. Scanner schedule set to every 15 minutes and resumed; housekeeping jobs resumed.
3. Native applications switched on; first native vacancy published.
4. Netlify deployment of the site with the connected form.

Launch gate, unchanged: no real candidate data before the privacy notice, malware protection, backups and the
end-to-end security tests are approved.

## 5. Inputs only Elias can give

Approved bilingual Privacy Notice; careers@sync-talent.io; Resend account and DNS; Cloudflare R2 account; legal review
of consent wording, retention and the `us-east4` region; Supabase Pro decision; Google billing after the trial; review
of who holds Owner or Editor on the scanner project; the decision in section 2.
