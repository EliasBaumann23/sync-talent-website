# Careers candidate applications: deployment register

What is installed on hosted systems, in which state, and on what evidence. Last updated 21 Dec 2026.
Evidence: **L** = read or called by Lovable on the date given; **O** = reported by Elias from his own console or script
output (the raw output was not seen by Lovable); **NV** = not verified.

## 1. Supabase project `whshftshatlasonqjsxe` (Free plan)

| Item | State | Evidence |
| --- | --- | --- |
| Migrations A rev 4, B rev 1, C rev 3, D rev 1 | Installed. Fingerprint `242648e52e02b89fd707110a4f488023 (609 lines)`; `careers_guard_document=8a6b7c702bb45cadf3f6459b8491aa25`, `careers_record_document_checks=9450f8c705ab8d94237158c354c61f73`; 25 Careers functions | L, 21 Dec (read-only) |
| Native applications switch | Off (`SELECT false`) | L, 21 Dec |
| Vacancy and history | 1 vacancy `external:draft`, checksum `d298c7094a4ea8024297754a52a64c36`; history `2fb155eecc78782d408be6fb1b2db11b` (2 rows) | L, 21 Dec |
| Records | `1,2,0,1,1,0,0,0,0,0,0,0,0,0,0`: 0 candidates, applications, documents, consents, notices, upload attempts, grants, erasures, limit rows; 0 job runs | L, 21 Dec |
| Staff and sign-in accounts | 1 account, `admin:true:e.baumann@sync-talent.io` | L, 21 Dec |
| Buckets | `careers-cv-quarantine`, `careers-cv`: private, PDF only, 10,485,760 bytes, 0 storage policies, 0 objects | L, 21 Dec |
| Scheduler extensions (`pg_cron`, `pg_net`) | Not installed | L, 21 Dec |
| `careers-apply` | ACTIVE, version 3 | O |
| `careers-housekeeping` | ACTIVE, version 4 | O |
| `careers-scanner` | ACTIVE, version 2 | O |
| Function source equals the reviewed package | Deployed by `supabase-deploy.ps1` from the manifest-checked package; not compared afterwards | NV |
| Secrets | Five from Stage 4.2A (`CAREERS_ALLOWED_ORIGINS`, `CAREERS_ALLOWED_HOSTNAMES`, `CAREERS_TURNSTILE_SECRET`, `CAREERS_LIMIT_KEY`, `CAREERS_CRON_SECRET`) plus the two scanner identifiers (subject, e-mail). Values never read | O; function of the scanner identifiers shown by qualification |
| Backup of the functions deployed before Revision 3 | `%USERPROFILE%\atlas-supabase-backup-before-rev3` on Elias's computer (11 files) | O |

## 2. Google Cloud project `sync-talent-atlas-scanner` (number 956453851773, Free Trial billing account)

Created by `gcp-deploy.sh` (8 of 8 stages, O). Region `us-east4`.

| Item | State |
| --- | --- |
| APIs enabled | Cloud Run, Artifact Registry, Cloud Build, Cloud Scheduler |
| Service accounts (no keys) | `careers-scanner-runtime` (no roles), `careers-scanner-trigger` (invoker on the service only), `careers-scanner-build` |
| Artifact Registry | repository `careers`, one image |
| Build source bucket | `sync-talent-atlas-scanner-build-source` |
| Cloud Run service `careers-scanner` | Private, 1 vCPU, 2 GiB, 0 to 1 instances; qualification mode off |
| Cloud Scheduler job `careers-scanner-poll` | **PAUSED**, parked schedule `0 0 1 1 *`. Activation needs two deliberate changes: schedule `*/15 * * * *` and resume |
| Temporary qualification jobs | Removed |
| Public binding, service account keys | None |
| Budget | Account-wide, MXN 100 a month, alerts at 20, 60 and 100 % of actual cost (an alert, not a limit) |

All rows O (deployment and qualification output of 21 Dec 2026).

## 3. Known exception: project Owner and Editor can invoke the private service

Only `careers-scanner-trigger` is granted the invoker role. Accounts with the project Owner or Editor role can also
call the service directly, because those roles contain the invoke permission; qualification observed this for the
Owner account. No IAM binding was changed. Consequence: an Owner can start a scan run or, while qualification mode is
on, a self-test. It gives no access to candidate data: Supabase accepts only the runtime identity. Control: keep Owner
and Editor membership of this project minimal; review it at launch and whenever staff change.

## 4. Not deployed, not active

Scheduler (paused), native applications (off), email, backups, erasure service, CV downloads for staff, privacy notice,
Supabase Pro, any connection between the public site and `careers-apply`. Nothing was deployed to Netlify.

## 5. Scripts (package `careers-scanner-stage-4.2b-rev3.3.zip`)

`gcp-preflight.sh`, `gcp-deploy.sh`, `supabase-deploy.ps1` (with `--yes`, never replaces the saved backup, safe to repeat),
`gcp-qualify.sh` 3.3 (enabled temporary jobs, production job untouched, verdict only when all 18 mandatory checks ran),
`backend-verify.sh`, `lovable-storage-link-check.py`, `gcp-rollback.sh`. Rollback by redeploying the saved functions has
not been exercised (NV).

## Package 5 and 6 (21 Dec 2026): nothing deployed

Prepared, not deployed: functions `careers-apply`, `careers-housekeeping`, `careers-scanner` (new revisions) and `careers-staff` (new); scanner container (worker change); Migration E; setting `CAREERS_TURNSTILE_SITE_KEY`. Hosted state read today (read-only): 1 vacancy, 2 history rows, 0 public vacancies, 1 staff member, 0 applications, both buckets private and empty, native switch off.

## Owner-side configuration confirmed by Elias (21 Dec 2026); verified by Lovable: nothing

Reported, not verified from here, no secret value seen: Resend (domain `mail.sync-talent.io` verified, sending-only key restricted to it, TLS enforced, tracking off, sender `SYNC TALENT Careers <notifications@mail.sync-talent.io>`, reply-to and team recipient `careers@sync-talent.io`, five Supabase settings); Cloudflare R2 (bucket `synctalent-careers-backup`, United States, Standard, private, lifecycle 36 days on `db/` and `inventory/`, token limited to object read and write on this bucket, 256-bit backup key held by Elias, five Supabase settings, USD 5 budget alert); Google Workspace collaborative inbox `careers@sync-talent.io` (second-user check outstanding). Privacy Notice: drafts exist, not supplied, not approved, not published.

Still not deployed after the final review cycle: the four functions (new revisions incl. the corrections), the scanner container change, Migrations E and F. Hosted state read today (read-only): 1 vacancy, 0 applications, switch off, Migrations E and F not installed, the backend role reads all 16 exported tables.
