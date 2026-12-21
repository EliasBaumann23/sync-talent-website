# Package 6: deployment and hosted acceptance, revised 21 Dec 2026 after the final review

**Nothing here has run on the hosted project.** No deployment, no migration, no fictional record, no activation.
Corrections and their tests: `package-5-review-corrections.md`.

## 1. Sequence

| # | Step | Run by | Changes hosted |
| --- | --- | --- | --- |
| 1 | Migration E: rehearsal, post-check, permanent run, post-check | Lovable | database structure |
| 2 | Migration F: rehearsal (built from the fingerprint after E), post-check, permanent run, post-check | Lovable | database structure |
| 3 | `supabase-deploy-package5.ps1` (saves, deploys four functions, sets the public site key, verifies the source both ways) | Elias, PowerShell | functions, one setting |
| 4 | `gcp-deploy.sh` (scanner container) | Elias, Cloud Shell | Cloud Run revision |
| 5 | `backend-verify-package5.sh`, `acceptance.ts baseline` | Lovable | no |
| 6 | `acceptance.ts prepare` | Lovable | three temporary identities |
| 7 | `acceptance-setup.sql` (temporary staff, fictional notice, switch on, fictional vacancy; proves the window is closed to real vacancies) | Lovable | yes |
| 8 | `gcp-acceptance-pump.sh` (temporary Scheduler job, about 40 minutes; production job stays paused) | Elias, Cloud Shell | temporary job only |
| 9 | `acceptance.ts run` (34 checks; erases every fictional application; closes the fictional vacancy and deactivates the temporary staff when it ends) | Lovable | fictional records |
| 10 | `acceptance-teardown.sql` (containment first, then clean-up) | Lovable | switch off, vacancy archived, temporary staff removed |
| 11 | `acceptance.ts finish` (identities deleted, integrity, report) | Lovable | identities deleted |

## 2. If anything fails or is interrupted

**Execute `acceptance-emergency-stop.sql` at once.** It needs nothing from the run, never refuses, and can be repeated.
You can paste it into the Supabase SQL editor yourself if I am not available; the result row must say `CONTAINED`.

| Then | Purpose |
| --- | --- |
| `acceptance.ts contained` | proof: switch off, nothing open, submissions refused |
| `acceptance-recover.sql` | reactivates only the temporary Admin, only while contained |
| `acceptance.ts cleanup` | erases every fictional application (works without the state file) |
| `acceptance-teardown.sql`, `acceptance.ts finish` | as in the normal sequence |

Alternative to the two clean-up steps: you erase the labelled fictional applications from the recruiter screen.
Functions: `supabase-deploy-package5.ps1 -Rollback` (reports success only when verified).

## 3. Executed, simulated, hosted-only

| Item | Status |
| --- | --- |
| Acceptance sequence, uninterrupted | **Executed on the local simulation: 31 passed, 0 failed, 3 not executed** (`package-6-local-simulation-report.md`). Real: database with all migrations incl. D, E, F, the function logic, the scanner worker with ClamAV and the PDF policy, a real browser on the real form. Stand-ins: sign-in, storage, Google identity, Turnstile, email provider, backup store |
| Interruption at eight points, emergency stop, containment proof, clean-up | **Executed on the local simulation: 8 of 8** |
| Migrations E and F rehearsals | **Executed locally** (hosted-like database), LF and CR+LF |
| Deployment, two-way source verification, rollback | **Simulated** against a stand-in CLI: 20 of 20. The layout of a real download is unverified; a difference fails the comparison |
| Cloud Shell trigger and measurement script | **Simulated** against a stand-in gcloud (unchanged since the previous cycle) |
| Snapshot export under load, erasure records, recovery drill | **Executed locally** (E13, E14, E16) |
| Hosted state | **Read-only on hosted today:** 1 vacancy, 0 applications, switch off, E and F not installed |
| Turnstile with the real widget and secret | **Hosted only.** If it refuses the automated browser, you submit the five fictional applications by hand on the acceptance page |
| Resend delivery (M02), R2 backup and erasure records (K01, E01) | **Hosted only** |
| Late result after lease expiry (S06), retention expiry (R01) | **Not possible on hosted**; executed locally |
| Cold start, memory, billed time, function time limit, CORS from the live site | **Hosted only** |
| Recovery drill on a separate Supabase project | **Not executed**, not part of this authorization; needed before launch |

## 4. Blockers

1. Your authorization (section 5).
2. **Where the acceptance page is served.** The allowed origin today is the Netlify site, whose deployment is not authorized. Options: (a) deploy the site to Netlify first; the form stays unavailable to the public; (b) add the Lovable address to the allowed origins and Turnstile hostnames for the run. I recommend (a): it tests the real origin.
3. For launch only: the approved Privacy Notice in both languages, the Supabase plan decision, the hosted recovery drill, the second-user check of the careers inbox.

## 5. One authorization request

"I authorize Package 6: Migrations E and F (each: rehearsal, then permanent); deployment of the four functions and the
rebuilt scanner; the acceptance run with three temporary identities, the fictional notice, native applications
switched on for the duration of the run on the fictional vacancy only, fictional applications that are erased
afterwards, test emails through Resend and backup objects in R2; the emergency stop whenever needed; the Scheduler
stays paused."

## 6. Owner actions, in order

| # | Action | Where | Time |
| --- | --- | --- | --- |
| 1 | Decide blocker 2 and send the authorization | chat | |
| 2 | When I say Migrations E and F are installed: `.\deploy\careers-applications\supabase-deploy-package5.ps1` from the extracted archive | PowerShell | 5 min |
| 3 | `bash gcp-deploy.sh` | Cloud Shell | 10 min |
| 4 | When I ask: `bash gcp-acceptance-pump.sh` | Cloud Shell | 40 min, unattended |
| 5 | Only if Turnstile refuses the automated browser: five fictional applications by hand | browser | 5 min |
| 6 | Confirm that the team notifications arrived at careers@sync-talent.io | mailbox | 2 min |

Everything else is run by me. Keep `acceptance-emergency-stop.sql` at hand during steps 6 to 10 of section 1.
