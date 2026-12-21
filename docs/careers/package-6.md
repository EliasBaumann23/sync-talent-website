# Package 6: deployment and hosted acceptance, prepared 21 Dec 2026

**Nothing here has run on the hosted project.** No deployment, no migration, no fictional record, no activation.
Every script was executed against a local or simulated environment; section 3 says which.

## 1. The scripts

| Script | Run by | Does |
| --- | --- | --- |
| `deploy/careers-applications/supabase-deploy-package5.ps1` | Elias, PowerShell | saves the three deployed functions, deploys four, sets the public Turnstile site key, downloads the deployed functions again and compares every file with the package. `-VerifyOnly`, `-Rollback` |
| `deploy/careers-scanner/gcp-deploy.sh` | Elias, Cloud Shell | rebuilds the scanner container (the worker now triggers maintenance) |
| `docs/careers/migration-e-hosted-rehearsal.sql`, `proposed-applications-migration-e.sql`, `migration-e-postcheck.sql` | Lovable, with authorization | Migration E: rehearsal, permanent run, check |
| `deploy/careers-applications/backend-verify-package5.sh` | Lovable | read-only check of the four endpoints |
| `acceptance/acceptance.ts prepare` | Lovable | three temporary sign-in identities |
| `acceptance/acceptance-setup.sql` | Lovable | temporary staff, fictional notice, switch on, fictional vacancy (never public) |
| `deploy/careers-scanner/gcp-acceptance-pump.sh` | Elias, Cloud Shell | triggers the scanner through a temporary job for about 40 minutes; reports cold start, run times, memory; production job stays paused |
| `acceptance/acceptance.ts run` | Lovable | 28 checks incl. five applications through the real form in a real browser; erases every fictional application |
| `acceptance/acceptance-teardown.sql` | Lovable | vacancy archived, temporary staff removed, switch off |
| `acceptance/acceptance.ts finish` | Lovable | identities deleted, integrity compared with the start, report written |

## 2. What the run covers

| Area | Checks |
| --- | --- |
| Deployed source equals the package | deployment script, automatically |
| Migration | rehearsal, permanent run, post-check, fingerprint |
| Visibility of the fictional vacancy | V01 |
| Admin-only access, Turnstile refusal | V02, V03, V04 |
| Real browser flow, upload, quarantine | A01 to A04 |
| Inspection, scanning, release; negative verdicts | S01, S02, S03 |
| Interrupted release, abandoned lease | S04, S05 |
| Staff download and access control | D01, D02 |
| Concurrency | C01, C02, E02 |
| Withdrawal, erasure | W01, E01, Z01 |
| Email, backup, scheduled maintenance | M01, M02, K01 |
| Cold start, memory, run times | Cloud Shell script |
| Final database and storage integrity, exclusion from figures | Z02, F01, F02, F03 |

## 3. Executed, simulated, hosted-only

| Item | Status today |
| --- | --- |
| Acceptance sequence (prepare, setup, run, teardown, finish) | **Executed on the local simulation: 28 passed, 0 failed, 3 not executed** (`package-6-local-simulation-report.md`). Real: database with all migrations incl. D and E, the function logic, the scanner worker with ClamAV and the PDF policy, a real browser on the real form. Stand-ins: sign-in service, storage, Google identity, Turnstile, email provider, backup store |
| `acceptance.ts baseline` (read-only) | **Executed on hosted** in read-only form: counts `1,2,0,1,1`, switch off, both buckets private and empty, public list empty |
| Deployment script: deploy, repeat, failure and retry, changed source detected, verify only, rollback, rollback without backup | **Simulated** against a stand-in CLI: 7 scenarios pass. The layout of a real download was not available to me; a difference would show as a failed comparison, not as a false pass |
| Cloud Shell script: normal, trigger failure, production job not paused, leftover job, interruption | **Simulated** against a stand-in gcloud: temporary job always removed, production job never triggered |
| Migration E rehearsal | **Executed locally** (hosted-like database), LF and CR+LF |
| Turnstile with the real widget and secret | **Hosted only**. A headless browser may be refused by Turnstile; then you submit the five fictional applications by hand on the acceptance page (about 5 minutes) and the script continues |
| Late result after lease expiry (S06) | **Hosted not possible** from outside the scanner; executed locally (P05 to P09) |
| Retention expiry (R01) | **Hosted not possible** without months passing; executed locally with a controlled clock (E05) |
| Email delivery, DNS authentication | **Hosted only**, needs Resend |
| Backup store, restore drill, database restore | **Hosted only**, needs R2; database restore steps 5 to 8 never executed anywhere |
| Cold start, memory, billed time | **Hosted only** |
| Supabase function time limit, CORS from the live site | **Hosted only** |

## 4. Blockers

1. **Authorization** of Package 6 as a whole (section 5).
2. **Where the acceptance page is served.** The form calls the backend from an allowed origin with the new site build. Today the allowed origin is the Netlify site, whose deployment is not authorized. Options: (a) deploy the site to Netlify first (the form stays unavailable to the public: switch off, no notice); (b) add the Lovable published address to the allowed origins and Turnstile hostnames for the run. I recommend (a): it tests the real origin.
3. **Approved Privacy Notice** for launch (not for the acceptance run, which uses a clearly fictional notice).
4. **Resend and R2**: decisions and accounts. Without them M02 and K01 report "not configured".
5. Supabase plan decision for launch (Free has no database backups and pauses inactive projects).

## 5. One authorization request (when you are ready)

"I authorize Package 6: Migration E (rehearsal, then permanent); deployment of the four functions and the rebuilt
scanner; the acceptance run with three temporary identities, the fictional notice, native applications switched on for
the duration of the run on the fictional vacancy only, and fictional applications that are erased afterwards; the
Scheduler stays paused."

## 6. Owner actions, in order

| # | Action | Where | Time |
| --- | --- | --- | --- |
| 1 | Decide blocker 2; decide Resend and R2 (optional for the run) | chat | |
| 2 | If approved: create the accounts and enter their settings (`email-and-backup-accounts.md`, section 3) | browser, terminal | 30 to 60 min |
| 3 | `.\deploy\careers-applications\supabase-deploy-package5.ps1` | PowerShell | 5 min |
| 4 | `bash gcp-deploy.sh` | Cloud Shell | 10 min |
| 5 | When I ask: `bash gcp-acceptance-pump.sh` | Cloud Shell | 40 min, unattended |
| 6 | Only if Turnstile refuses the automated browser: five fictional applications by hand | browser | 5 min |
| 7 | Check that the two test emails arrived (if Resend is configured) | mailbox | 2 min |

Everything else (migration, checks, setup, tests, teardown, report) is run by me.
