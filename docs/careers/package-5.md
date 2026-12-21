# Candidate applications: Package 5 (built and tested locally, 21 Dec 2026)

Nothing in this package is deployed, activated or written to the hosted project. Native applications stay switched off,
the Cloud Scheduler job stays paused, the site is not deployed to Netlify, no migration was run, no service was bought.

## 1. What was built

| Area | Where | Behaviour |
| --- | --- | --- |
| Staff CV download | `careers-staff` (`_shared/careers/staff.ts`), Download CV button | Authorized for the verified staff member (120 s), used once through that person's own session, file streamed after size and SHA-256 are verified; no storage address reaches the browser; both steps in the history |
| Form connection | `src/lib/careers/apply-client.ts`, `ApplicationForm`, `Verification` | Context, Turnstile, upload with progress, finalization; a repeat after a connection problem completes the same attempt; six distinct refusal messages in EN and ES |
| Lifecycle in the recruiter UI | `ApplicationDetail`, `recruiter-data.ts` | Download, erase (Admin, typed confirmation, reason), withdrawal of the future-opportunities consent (Admin, own session, database-enforced) |
| Erasure | `_shared/careers/erasure.ts` | Files leave both buckets and the backup and are confirmed gone before anything is anonymized; fails closed; safe to repeat |
| Retention | `_shared/careers/retention.ts` | Daily: dates recalculated from vacancy closure and consent, due applications erased, never Hired or Legal hold |
| Storage reconciliation | `_shared/careers/reconcile.ts` | Removes files without a live record, reports records without a file; at most 1,000 objects a run |
| Schedule | `_shared/careers/maintenance.ts`, worker `maintain` step | The existing scanner job triggers all due processes; no second Scheduler job, no database scheduler, no migration |
| Email | `_shared/careers/email.ts` | Queue, EN/ES confirmation, team notification without candidate details, 8 attempts over 3 days, idempotency key per message |
| Backup | `_shared/careers/backup.ts`, `s3.ts` | AES-256-GCM copy per released CV, 35 daily inventories, weekly verification, restore that never brings back an erased document |
| Privacy Notice | `src/lib/careers/privacy-notices.ts`, `scripts/careers/privacy-notice.ts` | Versioned registry (empty); the form opens only when the server's version equals the published text by checksum |
| Monitoring | structured log lines, `careers_job_runs` | Every process records succeeded or failed; a run that lost its lock is never recorded as succeeded |
| Fictional acceptance records | slug prefix `acceptance-test-` | Listed and labelled, excluded from the counters |
| Native switch | `proposed-native-switch-on.sql` / `-off.sql` | Prepared, not executed; off restores the Migration B text exactly |

## 2. Tests (all local, fictional data)

| Suite | Result |
| --- | --- |
| Backend, real local database (`tests/careers/apply/run.sh`) | 49/49 + Package 5 10/10 |
| Recruiter data access, real local database | 21/21 |
| Site unit tests (`tests/careers`) | 55/55 |
| Scanner: suite 22/22, revision 16/16, worker 18/18 (real ClamAV and qpdf) | pass |
| `deno check` of the four functions; site build | clean |
| Browser, fictional preview | download, erase, role limits: pass |

Two defects found in existing tests and corrected: the recruiter test data predated Migrations C and D (it wrote document
results and an anonymization directly, which the database now refuses), so that suite had not been runnable since.

## 3. Not verified (hosted only)

Turnstile in a real browser; the staff endpoint with a real session; Resend delivery, SPF/DKIM/DMARC; R2 reads and
writes; a real maintenance run from Cloud Run; behaviour at Supabase's function time limit; CORS from the live site.

## 4. Settings to enter before Package 6 (names only; values never pass through Lovable)

| Name | Needed for | Without it |
| --- | --- | --- |
| `CAREERS_TURNSTILE_SITE_KEY` | the form | form stays unavailable |
| `CAREERS_RESEND_API_KEY`, `CAREERS_EMAIL_FROM`, `CAREERS_TEAM_EMAIL`, `CAREERS_SITE_URL`, optional `CAREERS_EMAIL_REPLY_TO` | email | emails stay queued, applications unaffected |
| `CAREERS_R2_ENDPOINT`, `CAREERS_R2_BUCKET`, `CAREERS_R2_ACCESS_KEY_ID`, `CAREERS_R2_SECRET_ACCESS_KEY`, `CAREERS_BACKUP_KEY` (32 random bytes, base64) | backup | backup reports "not configured"; erasure still works |

## 5. Package 6 (hosted acceptance), prepared

1. Elias: enter the settings; `supabase-deploy-package5.ps1`; rebuild the scanner container (`gcp-deploy.sh`, worker changed).
2. Lovable: `backend-verify-package5.sh` (read-only), database baseline.
3. With authorization: Privacy Notice registered, switch on, fictional vacancy `acceptance-test-…`, fictional applications
   submitted in a real browser, scanner run, staff download, emails, backup, erasure, retention, reconciliation.
4. Switch off, baseline, report. Fictional anonymized records remain, as decided.
