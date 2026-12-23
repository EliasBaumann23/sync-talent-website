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

## Package 6 (22 Dec 2026, UTC): database stage executed on hosted

Authorized by Elias with archive `careers-applications-package-5-rev1.zip` (SHA-256 `fd4d3312…ed4b`, 119 manifest entries, verified).

| Item | Result | Evidence |
| --- | --- | --- |
| Preflight baseline | fingerprint `242648e52e02b89fd707110a4f488023 (609 lines)`, vacancy `d298c709…`, history `2fb155ee…`, counts `1,2,0,1,1,0,0,0,0,0,0,0,0,0,0`, switch off, 1 account, 1 Admin, buckets private and empty, 0 job runs | O (read-only query) |
| Migration E hosted rehearsal | 10 groups: 9 full, E07 partial (Editor/Admin creation not executed there), 0 failed; rolled back, baseline confirmed | O |
| Migration E permanent | fingerprint `40aa8c90ae7a948f38f5ef708be00d96 (612 lines)` = rehearsal; `careers_sync_public_and_audit=159b5325…8f7d`, `careers_guard_acceptance_job=948c194e…2340`; 26 functions; no temporary membership | O |
| Migration F hosted rehearsal (`migration-f-hosted-rehearsal.sql`, SHA-256 `14991e1a…6275`, built from the state after E) | 7 groups, all full; rolled back | O |
| Migration F permanent | fingerprint `69511c6603f54dee6a7ed132169b2772 (615 lines)` = rehearsal; `careers_export_snapshot=7a2db6e2…c774`, `careers_guard_acceptance_window=28c92687…c2`; 28 functions; table grants unchanged | O |
| After both | vacancy, history, counts, accounts and storage identical to the baseline; native switch `SELECT false` | O |
| Site on Netlify | **Already live before this stage.** The site is redeployed by Netlify from the connected repository on every saved change, so the Package 5 site code has been at `https://sync-talent.io` since it was committed; the earlier statement "nothing was deployed to Netlify" in this register was wrong. Compared with a build of the reviewed source: same code, differing only in file order inside bundles and one unused public setting. No fictional fixtures in the published files; `/dev/*` preview pages return 404; no fictional vacancy in the sitemap or the public feed | O |
| Production Scheduler paused | NOT VERIFIED from here (Google Cloud is reachable only from Elias's Cloud Shell; the scripts check it) | NV |

Finding: `gcp-deploy.sh` in the Rev1 archive expects the scanner at `scanner/`, the archive holds it at `services/careers-scanner/`. The script stops before changing anything. Workaround without altering any archived file: copy that folder to `scanner/` in Cloud Shell (the manifest still verifies; the copy is compared with `diff -r`).

## Package 6 (22 Dec 2026, UTC): archive delivery finding

Elias's download of `careers-applications-package-5-rev1.zip` had SHA-256 `a5ffbcaf…9d8b` and an empty `deploy` folder after `Expand-Archive` (Windows PowerShell 5.1). The stored file in Files was re-read: SHA-256 `fd4d3312…ed4b`, 396,132 bytes, 119 manifest entries verify, all deploy files present. Cause of the differing download: NOT IDENTIFIED from here (the downloaded bytes are not visible to Lovable). Delivered instead `careers-applications-package-5-rev1-windows.zip` (SHA-256 `541bdc5e9cab262ee1c335009edfc67cfbc66e35523536a40cac97cc3724924e`, 390,094 bytes, 120 files = 119 + manifest, no directory entries): same 120 files, byte-identical, same `MANIFEST.sha256`; only the container differs. Extraction and the manifest check were run with PowerShell 7.6 `Expand-Archive` on Linux; Windows PowerShell 5.1 itself NOT VERIFIED. No hosted change in this step.

## Package 6 (22 Dec 2026, UTC): Action A, source comparison finding

Elias's run (Windows PowerShell 5.1, archive `…-rev1-windows.zip` verified, 119 entries): backup of the three earlier functions taken (13 files, `atlas-supabase-backup-before-package5`), four functions deployed and ACTIVE (`careers-scanner` 14, `careers-housekeeping` 16, `careers-staff` 2, `careers-apply` 15), site key set, then `SOURCE COMPARISON FAILED`: 50 of 53, `careers-staff` without `_shared/careers/maintenance.ts`, `reconcile.ts`, `retention.ts`.

| Item | Result | Evidence |
| --- | --- | --- |
| Cause | Defect in the verifier, not in the deployment. `careers-staff` reaches the three modules only through `runtime.ts` line 7, `import type { MaintenanceDeps } from './maintenance.ts'` (and from there `retention.ts`, `reconcile.ts`). A type-only import is erased when the function is built; the platform does not store a module reached only that way. The verifier followed every `from '…'` text and so required them. | O: Deno's own module graph (`deno info --json`) marks that edge `type`; the code-only graph of the four functions is 15/13/12/10 = 50 files, the full graph 53; the difference is exactly these three, in `careers-staff` only |
| Are they needed at run time by `careers-staff`? | No. No dynamic import exists in the staged functions; `MaintenanceDeps` is used only as a return type annotation. The same modules ARE loaded by `careers-scanner` and `careers-housekeeping`, where they were downloaded and found identical. | O |
| Deployed `careers-staff` complete | Its 12 loaded files were downloaded and identical in Elias's run (part of the 50). Live: `backend-verify-package5.sh` 10 of 10 (403 foreign origin, 401 no/false session, 405 GET, 204 preflight; scanner/housekeeping 404; apply context not accepting, no key handed out). The 401 body `{"ok":false,"code":"unauthorized"}` comes from the function's own handler, which cannot run unless every loaded module resolved. | O |
| Platform behaviour itself (what the hosted bundler stores) | Inferred from the exact match above; the bundler was not inspected. | NV |
| Hosted state (read-only) | fingerprint `69511c6603f54dee6a7ed132169b2772 (615 lines)`, switch `SELECT false`, 28 functions, 1 vacancy (draft, external), 0 fictional vacancies, 0 applications/documents/job runs, 1 account, buckets private and empty | O |
| Correction | `supabase-deploy-package5.ps1`: runtime imports stay required and identical; a module reached only through `import type`/`export type … from` may be absent, must be identical when present, and each absent one is printed; any other file still fails. Only the exact type-only statement forms qualify, everything else counts as loaded. `-VerifyOnly` also reports (read-only) whether the rollback baseline is self-contained. The script's list of loaded files equals Deno's code graph for all four functions. | O: `tests/careers/deploy/run.sh` 28 of 28 (incl. rollback from a baseline without a type-only module); the approved script reproduces "50 of 53" against the stand-in, the corrected one passes with four downloads and no other call |
| Artifact | `careers-package-5-verify-rev2.zip` (SHA-256 `33ced0a4d503a9f185537afbe01183791e64fbb2f88967d345523db02c03a7c1`, 5,186 bytes) holding `supabase-deploy-package5-rev2.ps1` (SHA-256 `ec6262b4e1d7803e4982f3fe3b0a58944db581ff3169c9a873308a4eaa33685a`). Function source in the repository is identical to the approved archive (`diff -r`); the only packaged file that differs is this script. | O |
| Advisory notices (7, unchanged) | `careers_apply_limits`, `careers_upload_intents`: RLS on, no policy, no table privilege for anon or signed-in users (closed by design, backend only). `careers_public_jobs`: the intended public allowlisted read. `careers_role`: returns only the caller's own role. `careers_use_download_grant`: needs a 32+ character single-use token bound to the calling staff member. None opens a path during the acceptance window. Leaked-password protection off: affects only passwords people choose; a dashboard setting, not changed. | O (privileges and function text read on hosted) |
| Windows PowerShell 5.1 run of the corrected script | NOT VERIFIED (tested with PowerShell 7 on Linux) | NV |

No hosted change in this step. Action B and acceptance not started.

## Package 6 (22 Dec 2026, UTC): Actions A and B reported complete; pre-window verification

Reported by Elias (not observed from the sandbox): four functions deployed (careers-scanner 14, careers-housekeeping 16, careers-staff 2, careers-apply 15); `-VerifyOnly` with the corrected script: 50 required files equal, three type-only modules not stored, rollback baseline 13 files untouched. Cloud Run revision `careers-scanner-00005-8dh` (image `rev-c3ba5417d7f2`, build `a222e28d-2446-4761-a76e-7d2b9b24a0ad`), private, 100% traffic, production Scheduler PAUSED; `gcp-qualify.sh`: 18 passed, 0 failed, 0 not run, QUALIFIED (its mandatory checks include qualification mode off, temporary jobs removed, production job paused, no public binding, no keys).

Verified read-only from the sandbox at 03:31 to 03:40 UTC:

| Check | Result |
| --- | --- |
| `backend-verify-package5.sh https://sync-talent.io` | 10 passed, 0 failed |
| Fingerprint | `69511c6603f54dee6a7ed132169b2772 (615 lines)`, unchanged since Migration F |
| Native applications | `SELECT false`; apply endpoint: not accepting, no key |
| Vacancy / history checksums | `d298c7094a4ea8024297754a52a64c36` / `2fb155eecc78782d408be6fb1b2db11b`, unchanged |
| Record counts | `1,2,0,1,1,0,0,0,0,0,0,0,0,0,2` (the last figure is the rate-limit counter of the endpoint checks; purged by maintenance) |
| Accounts, staff, storage | 1 account, 1 active Admin, no temporary identity, both buckets private, 0 files |
| Isolation and containment | four vacancy triggers enabled (`careers_guard_acceptance_job`, `careers_guard_acceptance_window`, `careers_sync_public_and_audit`, `careers_validate_job`), function texts equal the post-check values, 0 fictional vacancies, 0 active native vacancies; acceptance scripts byte-identical to the approved archive (emergency stop `ae420abc…3646`) |
| Acceptance origin | `https://sync-talent.io`: allowed by `careers-apply` and `careers-staff` (204 preflight), `/admin/login` and `/admin/acceptance/…` served, `/dev/*` 404, sitemap without fictional entries; the Lovable address is refused (403) |
| Security notices | the same seven, none opens a path during the window |
| `careers_export_snapshot` | answers with the backend key: format `sync-careers-export/2`, 16 tables |

**Blocker found: the backup store refuses the function.** The qualification's maintenance run at 03:28 UTC recorded `cv_backup` failed (1) and `backup_verify` failed (3); the function log shows `export_failed`. The snapshot itself works (above), so the failures are the four requests to Cloudflare R2 (one write, three listings). The request-signing code was tested against an independent S3 server with signature checking (`rclone serve s3`): write, list, read, delete pass, a wrong secret gives 403. The cause is therefore in the stored R2 settings or the R2 token; which one is NOT IDENTIFIED (the function does not log the status code, and the settings are not readable from here).

Consequence: an erasure writes its record to the backup store first and is refused when the store does not answer. With the store in this state the fictional applications could not be erased. **The acceptance window was not opened.** No identity, notice, vacancy or application was created.

Gate before the window: a `cv_backup` run that succeeds with 0 failures after the settings are corrected (it is retried 55 minutes after a failure, at the next scanner trigger).

## Package 6 (22 Dec 2026, UTC): hosted acceptance paused at a checkpoint

First hosted run 04:41 to 05:19 UTC: 14 checks passed, 6 failed, 15 not executed. Cause of the failures: Cloudflare's bot check gives no verification to an automated browser (5 checks) and no `upload_cleanup` run had succeeded yet inside the window (1 check, timing). `acceptance-emergency-stop.sql` executed: CONTAINED. Elias chose the approved fallback (five fictional applications by hand) and paused the work for the night.

State verified read-only at 05:53 to 06:02 UTC: native applications off, fictional vacancy `acceptance-test-run-1` closed, temporary Admin and Editor registrations inactive, 3 temporary sign-in identities kept (deleted by the last step of the run), 0 applications, candidates, documents, upload attempts and stored files, `acceptance.ts contained` X01 to X03 passed. The window was not reopened.

Prepared, not executed on hosted, authorization pending: `acceptance-reopen.sql`, `ACCEPTANCE_BY_HAND=1`, `acceptance.ts resume`, `restore_fixtures.sh`. Checkpoint, results and the continuation steps: `docs/careers/package-6-checkpoint.md`, `docs/careers/package-6-hosted-checkpoint.json`, `docs/careers/package-6-hosted-attempt-1-results.json`.

## Package 6 (22 Dec 2026, UTC): hosted acceptance run 2 completed and torn down

- 16:59 window reopened (`acceptance-reopen.sql`); four fictional applications submitted by hand by Elias; file 5 blocked by his antivirus, not bypassed.
- 17:27 `acceptance-teardown.sql` executed unchanged; `acceptance.ts finish`: F01, F02, F03 passed. Nothing deployed, no schema migration.
- Result: 29 passed, 1 failed (M01), 8 not executed. Report and findings: `docs/careers/package-6-hosted-acceptance-report.md`.
- Final state (observed): applications off, fictional vacancy archived, 1 account, 0 un-erased applications, 0 stored files.
- Open: backup store probably not configured on hosted (not verified; the 04:23 UTC "gate passed" statement is withdrawn); M01; A03/S03 not executed. No production launch authorized; production Scheduler paused (as reported by Elias, not verified from here).

## Package 6 (22 Dec 2026, UTC): backup configuration corrected by Elias; remediation package prepared, nothing deployed

- 17:38:09 `cv_backup` succeeded in 2.34 s after Elias re-entered `CAREERS_R2_ENDPOINT` and `CAREERS_R2_BUCKET`; operator answer `exported:112, configured:true` (reported by Elias); the exported tables hold 112 rows (observed).
- Earlier "succeeded" backup runs of 22 Dec (04:23 and 16:55 to 17:31) ran without a store (`configured:false`, reported by Elias). The 10 erasure-ledger entries of run 2 have no record in the store yet.
- Prepared, not deployed: fail-closed backup correction, targeted acceptance, isolated recovery drill, operator commands. See `docs/careers/package-6-remediation.md`.

## Package 6 (22 Dec 2026, UTC): remediation finalized after Elias's decisions; nothing deployed

- Decisions recorded: fail-closed backup approved; Admin-only emergency erasure kept under six conditions; email fails closed; S04, S05, S06, R01 local-only; A03 not executed through the form.
- Built and tested locally only: emergency notice outside database and store (`notice.ts`), automatic completion of erasure records on every maintenance trigger, mandatory notice statement in the recovery tool, `emailSetup`, operator tasks `erasure_records` and `email_events`, Admin notes in the Applications module.
- Hosted, observed read-only 18:21: applications off, 1 account, 0 un-erased applications, 0 stored files, 10 ledger entries without records in the store, last run `cv_backup` 17:38:09.
- Report and execution sequence: `docs/careers/package-6-remediation.md`. Package: `careers-package-6-remediation-final.zip` (SHA-256 `3d52a2b5edb2d9b2e53dcf3edcfd4f9d14151f6a5ed0690fd494609c6249518b`, 122 files). The earlier `careers-package-6-remediation.zip` is superseded.

## Package 6 (22 Dec 2026, UTC): remediation deployed and recovery drill passed (reported by Elias, 19:06)

- Package `careers-package-6-remediation-final.zip` (SHA-256 `3d52a2b5…518b`, equal to the saved file); deployment exit 0; source comparison 53 files of 4 functions; three type-only modules absent as expected.
- Backup `configured:true`, export 112 rows; two consecutive `backup_verify` runs with `failed:0`; erasure records `ok:true`, store available, ledger 10, pending 0.
- Both team notification emails received; team mailbox searched, no emergency erasure notice.
- Recovery drill against R2 (Cloud Shell, Bun 1.5.0): 21 of 21; export `db/2026-12-22`; 104 rows in 16 tables loaded; 8 erasure records carried forward, restored ledger 10 entries; four erased applications remain anonymized; temporary database and decrypted files destroyed.
- 8 records for 10 ledger entries (observed in the hosted ledger): 5 `anonymized` rows name 4 applications, 5 `full` rows name 4 people; one record per erased application or person.
- Not executed: targeted hosted acceptance (window closed, authorization pending). No production launch; production Scheduler paused.

## Package 6 (22 Dec 2026, UTC): targeted hosted acceptance completed and torn down

- 19:16 window opened (`acceptance-targeted-open.sql`, unchanged; vacancy `acceptance-test-run-2`, never public); 19:28 `acceptance-teardown.sql` executed unchanged; `finish`: F10, F11, F12 passed.
- Result (observed): 19 passed, 0 failed, 0 not executed: B10, P10, T01 to T14, F10 to F12. Report: `docs/careers/package-6-targeted-acceptance-report.md`.
- Covered on hosted: server-side intake, release of clean CVs, antivirus verdict (T04), encrypted backup copy (T05), backup removal on erasure (T06), recovery of a lost file (T07), no restore of erased or unreleased data (T08), export and erasure records (T09, T14), email accepted by the provider (T12), four maintenance processes (T11).
- Not verified: the three restore answers shown in Cloud Shell, email delivery events and inbox receipt, Scheduler state and the `stop` command (owner side).
- Final state: applications off, fictional vacancies archived, temporary identity deleted, 0 un-erased applications, 0 stored files. No production launch.

## Package 6 (22 Dec 2026, UTC): operator evidence recorded; remediation phase closed; readiness review (read-only)

- Reported by Elias: restore Z `restored`, X `refused`, Y `refused` (HTTP 200); `email_events` `accepted:10`, `provider:not_permitted` (the sending-only key stays restricted, by decision); `stop`: secret file removed, production Scheduler `careers-scanner-poll` PAUSED, no temporary jobs; loop: 7 backup runs, 21 configured, 0 not configured, 0 non-200; last export 179 rows, last backup check succeeded.
- Remediation acceptance criteria met; limitations and the consolidated results: `docs/careers/package-6-final-report.md`.
- Review findings: 7 advisor findings assessed (6 intended or low, leaked-password protection open); no real Privacy Notice recorded; site dependency vulnerabilities; Supabase plan decision open. Nothing changed on hosted.

## Final mandate (22 Dec 2026, UTC): local implementation only, nothing deployed or changed on hosted

- Dependencies: indirect updates, `zod` 4.6.6, `seroval` 1.6.11, `vite` 8.4.5; public `/mcp` endpoint and `@lovable.dev/mcp-js` removed (Elias's choice). Advisories 96 → 3 (development tools).
- Two-step sign-in: screens implemented; enforcement prepared (`proposed-applications-migration-g.sql`, staff session check). Local: 13 of 13, 9 of 9, 5 unit tests. Not tested against the real sign-in service.
- Privacy Notice `ST-PRIVACY-CAREERS-v1.0` prepared, unpublished, unregistered; checksums en `1fbfdee4d62175bf28d9dc36a2994279cb31a04bac9d866dc6ea5802214bf32f`, es `2e8dd0dd7a58e3eddbda0137428cde2cc125df77889f4ee88f4b997531de18e4`.
- Staged function source now differs from the deployed functions in `_shared/careers/session.ts`; a new verified package is needed before the next function deployment.
- Handbook `operations-handbook.md`; register and activation checklist `launch-readiness.md`.

## Final execution phase (22 Dec 2026, UTC): package prepared, nothing deployed or changed on hosted

- Owner decisions recorded in `final-execution-package.md` (layout correction approved; manual workflows, three development-tool advisories, isolated emergency-erasure qualification and the E13 limitation accepted; no second Admin; Pro purchased by the owner).
- Read-only state about 19:55: applications off; no active vacancy; 1 account, 1 active Admin, 0 authenticators; `careers_role()` as installed on 7 Dec; only `ACCEPTANCE-TEST-1` notices registered.
- Site: live `/admin/login` served 1 of 5 entry files of a build of the current source at 19:56; automatic publication by Netlify NOT VERIFIED either way (open owner decision).
- Prepared: `migration-g-hosted-rehearsal.sql`, `migration-g-postcheck.sql` (local 17 of 17 with the migration and its rollback), `mfa-qualify.ts` with two SQL steps (code generator verified against RFC 6238; hosted phases not tested), simplified notice proposal (not published).
- Staff backend package `careers-final-execution-package.zip` (SHA-256 `a5112588ff491917a514a1f20c0aa2bb40b5b8bfece214533429aa07babddb49`, 125941 bytes, 40 files plus `SHA256SUMS.txt`): one function file differs from the deployed package (`_shared/careers/session.ts`), 25 identical; deployment script identical. The archive does not contain its own description's checksum line: the copy of `final-execution-package.md` inside names the register for it.

## Netlify and two-step operator checkpoint (22 Dec 2026, 20:14 UTC)

- Operator evidence (Elias): Netlify automatic publishing locked; published production commit `main@2008210`; TOTP enabled, maximum 10 factors per user; public sign-up, anonymous sign-in and manual linking disabled; email confirmation enabled; two authenticators registered (20:09:09 and 20:11:10 UTC), each tested in its own incognito session, both reached the Admin portal after a code; recovery through the second authenticator confirmed.
- Read-only readiness check, about 20:16 UTC: `mfa-qualify.ts status` READY (active Admin, 2 confirmed authenticators); database shows 1 account, 2 verified TOTP factors with the same timestamps, 3 sessions all two-step, no active vacancy, `careers_role()` still without enforcement; live site answers 404 on `/mcp`.
- Nothing deployed or changed on hosted. Next: staff backend deployment from `careers-final-execution-package.zip` (owner), then fingerprint and rehearsal of Migration G (owner), then enforcement only on explicit authorization.

## Two-step enforcement installed and qualified (22 Dec 2026, about 20:57 to 21:05 UTC)

- Operator evidence (Elias): archive and file checksums PASS; deployment PASS; source comparison 53 of 53 files of 4 functions, repeated with `-VerifyOnly`; three type-only modules not stored; rollback baseline of 13 files untouched. Hosted rehearsal `REHEARSAL_RESULT passed`; fingerprint before `69511c6603f54dee6a7ed132169b2772 (615 lines)`, with enforcement `0ffcdb612d4134de5897757d81f6adeb (615 lines)`; original value reconfirmed afterwards.
- Authorization: Elias, 20:35 UTC, Migration G exactly as reviewed and rehearsed, post-check and hosted qualification.
- G3: `proposed-applications-migration-g.sql` applied unchanged: `two-step sign-in enforced`, owner `sync_careers_role_reader`, definer, signed-in may call, anonymous may not.
- G4: post-check: enforced true, no temporary membership, 1 active staff, 0 without authenticator. Fingerprint `0ffcdb612d4134de5897757d81f6adeb (615 lines)`: equals the rehearsal.
- G6: `prepare` P01; `mfa-qualify-open.sql` unchanged; `run` Q01 to Q09 PASS (9 passed, 0 failed); `mfa-qualify-close.sql` unchanged; `finish` F01. Afterwards: 1 account, no test identity, 2 authenticators, staff register `admin:true`, applications off, 0 active vacancies. Local state file with the temporary password deleted.
- Open: G5 (owner signs out and in with a code, opens Positions and Applications): NOT VERIFIED until reported.

## Final completion mandate: operator evidence and read-only security check (22 Dec 2026, 21:21 UTC)

- Operator evidence (Elias): G5 personal Admin access confirmed; both authenticators registered and tested; Netlify automatic publishing locked; Supabase Pro active, USD 25 a month base, Spend Cap on; public registration, manual identity linking and anonymous sign-in off; email confirmation, secure email change, secure password change and current-password requirement on; leaked-password protection on; minimum password length 12 with lower case, upper case, digits and symbols; session time-box 12 hours, inactivity timeout 1 hour, access token 3600 seconds; refresh token compromise protection on, reuse interval 10 seconds; Admin sign-in with a code successful after the changes; password changed; sign-out and sign-in with the new password and a code successful.
- NOT VERIFIED: Micro compute upgrade (initiated, completion not confirmed); actual expiry behaviour of the session limits (not tested).
- Read-only check, 21:21 UTC: advisor lists 6 security findings (2 tables with access rules on and no policy; `careers_public_jobs` callable signed-out and signed-in; `careers_role` and `careers_use_download_grant` callable signed-in); the leaked-password finding is no longer listed. Database: 1 account, 0 test identities, 2 confirmed authenticators, 1 session (two-step), 1 active staff member, 0 active vacancies, 0 fictional active, `careers_native_applications_enabled()` is `SELECT false`, `careers_role()` contains the two-step check. Privacy notices recorded: only `ACCEPTANCE-TEST-1` (en, es).
- Nothing deployed, migrated, published or changed on hosted. Handbook (sections 0, 14, 15, 16) and launch register (sections 6, 7) finalized.


## Controlled launch mandate: notice publication commit prepared (22 Dec 2026, 21:39 to 21:45 UTC)

Reported by Elias (O), not readable from here: Supabase Pro active, USD 25 a month base, Spend Cap on; Micro compute
completed (1 GB, 60 connections, us-east-1); Site URL corrected to `https://sync-talent.io`; reset address in the
redirect list; two-step sign-in on all six owner accounts (Supabase, Google Cloud, Cloudflare, Resend, Netlify,
GitHub); sign-in with the new password succeeded; Netlify locked; Scheduler last confirmed paused; legal approval of
Privacy Notice v1.0 in English and Spanish; effective date = publication date; simplified notice declined.

Done by Lovable: site code only. `ST-PRIVACY-CAREERS-v1.0` moved to the published list with effective date
2026-12-22, wording untouched (checksums en `1fbfdee4d62175bf28d9dc36a2994279cb31a04bac9d866dc6ea5802214bf32f`,
es `2e8dd0dd7a58e3eddbda0137428cde2cc125df77889f4ee88f4b997531de18e4`). 67 site tests, build, page checked in both
languages. Commit: "Careers: publish Privacy Notice ST-PRIVACY-CAREERS-v1.0 (en, es), effective 2026-12-22".
Hosted: nothing changed. Not published, not registered; applications off; Scheduler not touched. Read-only state
at 21:42 UTC: `launch-readiness.md` section 6.


## Privacy Notice v1.0 published and registered (22 Dec 2026, 21:51 to 21:54 UTC)

Reported by Elias (O): commit `0f22935` published by hand in Netlify; both language versions seen; lock on.
Verified by Lovable: both live texts contain the approved wording exactly; version `ST-PRIVACY-CAREERS-v1.0` and date
2026-12-22 shown. Registration (authorized by Elias): two rows added to `careers_privacy_notices`, effective
2026-12-22 06:00 UTC, checksums en `1fbfdee4d62175bf28d9dc36a2994279cb31a04bac9d866dc6ea5802214bf32f`, es
`2e8dd0dd7a58e3eddbda0137428cde2cc125df77889f4ee88f4b997531de18e4`; v1.0 is the version in force for both languages;
the test notices remain, unselected. Nothing else changed on hosted: applications off, no vacancy active, Scheduler
not touched, no function deployed, no setting changed. Closed-state check: `launch-readiness.md` section 6.

### 22 Dec 2026 22:36 UTC — activation gate: NO-GO, applications remain off
Operator evidence (O): Scheduler `careers-scanner-poll` ENABLED, every 15 minutes, no temporary jobs. Read-only check at
22:36 UTC: since the resume only `email_retry` (3 runs, 0 failed) and `upload_cleanup` (1 run, 0 failed) have run; no
`cv_backup` or `backup_verify` run after the resume (last: 19:27 UTC), so the backup gate is NOT VERIFIED. `configured:true`
and pending erasure records are not readable from the database; operator reading required. Passed: two-step enforcement on,
1 account, 0 test identities, 2 authenticators, notice `ST-PRIVACY-CAREERS-v1.0` selected in en and es with the approved
checksums, 0 active or public vacancies, 0 stored files, 0 un-erased applications, email queue unchanged (10 sent, 4 dead,
none new). `careers_native_applications_enabled()` unchanged (`SELECT false`). Nothing changed on the hosted system.
Credit balance read before the check: 3.19.

### 22 Dec 2026 23:41 UTC — native applications switched ON (GO)
- Authorization: Elias, 23:33 UTC, including use of the credit reserve.
- Operator evidence (Cloud Shell, 23:29 UTC): backup run `configured:true`, `exported:181`, `failed:0`; both backup checks `configured:true`, `failed:0`, `export_verified:2026-12-22`; erasure records `store:available`, `ledger:16`, `pending:0`, `confirmed_until 23:29:23`; both temporary secret files removed (operator-reported).
- Gate re-read at 23:33:46 UTC: runs since the Scheduler resumed all succeeded with 0 failed (backup 1, backup check 2, email 7, upload clean-up 2); ledger still 16 (no erasure after the confirmation); enforcement on; 1 account, 2 authenticators, 0 test identities; 0 active or fictional vacancies; notice `ST-PRIVACY-CAREERS-v1.0` en/es with the approved checksums; 0 un-erased applications, 0 files.
- Change: `docs/careers/proposed-native-switch-on.sql` applied unchanged between 23:34 and 23:41 UTC.
- Verified at 23:41:11 UTC: switch reads `SELECT true`; anonymous may not call it, service role may, not a definer function; two-step enforcement on; notice selection unchanged; 0 public positions; vacancies 1 draft, 2 archived (none published; JARVA untouched); ledger 16.
- Not done: no vacancy published, no function deployed, no security setting changed, Netlify auto publishing untouched.
- Reverse: `docs/careers/proposed-native-switch-off.sql` (refuses while a native vacancy is active).

### 23 Dec 2026 16:55 UTC — native publication controls corrected (site, not published)
- Reported by Elias: the OMP native draft could not be published; the staff screens blocked every native vacancy irrespective of the switch. The GO of 22 Dec is qualified accordingly.
- Change: site code only (see `launch-readiness.md` section 8). No hosted change; read-only checks only.
- Tests: 78 of 78 site tests, type check, production build. Browser check of the staff screens NOT EXECUTED.
- Published version stays `0f22935` until Elias publishes by hand; rollback target `0f22935`.

