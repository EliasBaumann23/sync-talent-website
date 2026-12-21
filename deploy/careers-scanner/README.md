# Atlas Careers Scanner: deployment, qualification, rollback

Approved for execution on 21 December 2026 (Stage 4.2B Revision 3.1 hosted deployment authorization). Design: `REVISION-3.md` (package) or
`docs/careers/scanner-revision-3.md` (repository).

## Owner steps (three, about 20 minutes, most of it waiting)

1. **Google Cloud Shell** (console.cloud.google.com, the `>_` button; signed in with the sync-talent.io account).
   Upload the package zip (three-dot menu, Upload), then:
   ```bash
   unzip -q careers-scanner-stage-4.2b-rev3.2.zip && cd careers-scanner-stage-4.2b-rev3.2/deploy/careers-scanner
   bash gcp-preflight.sh        # read-only; send the output if anything says FAIL
   bash gcp-deploy.sh           # asks for the project ID once; prints the next command
   ```
2. **Windows PowerShell**, in the unpacked package, the command printed by step 1:
   ```powershell
   .\deploy\careers-scanner\supabase-deploy.ps1 -Subject <number> -Email careers-scanner-runtime@sync-talent-atlas-scanner.iam.gserviceaccount.com
   ```
3. **Google Cloud Shell** again: `bash gcp-qualify.sh` and send its output (it contains no credential).

Lovable then runs `backend-verify.sh`, the storage link check and the read-only database baseline, and reports.
The Scheduler job stays paused throughout; resuming it is the later activation decision.

## Rollback

- **Supabase:** `supabase-deploy.ps1` first saves the functions deployed at that moment to
  `%USERPROFILE%\atlas-supabase-backup-before-rev3`. `supabase-deploy.ps1 -Rollback` removes the two scanner settings and
  the `careers-scanner` function, then redeploys the saved `careers-apply` and `careers-housekeeping`. The five secrets of
  Stage 4.2A are never changed. Redeploying a downloaded copy is NOT VERIFIED until it has been done once; the fallback is
  the reviewed package of the earlier revision.
- **Google Cloud:** `bash gcp-rollback.sh pause | block | previous | delete`. `pause` only stops runs: the service, the
  image and the build source stay and image storage can still be billed. Only `delete` removes the resources; enabled
  APIs stay enabled (no charge by themselves). Neither level is a guarantee of zero cost while the project exists.
- Any one of pausing the job, removing the invoker binding or removing the Supabase settings stops all processing; CVs
  then stay in quarantine.

## Known exception to the trigger-only invocation model (recorded 21 Dec 2026)
The only identity GRANTED the invoker role on the Cloud Run service is `careers-scanner-trigger`. Accounts holding the
project Owner (or Editor) role can also invoke the private service directly, because that role includes the invoke
permission; hosted qualification observed HTTP 200 for the Owner account. No IAM binding is changed for this. It gives
no access to candidate data: Supabase accepts only the runtime identity and answered the Owner's Google token with 404.
Keep Owner membership minimal. `gcp-qualify.sh` (revision 3.3) reports this as KNOWN EXCEPTION, not as a failure.

`gcp-qualify.sh` 3.3: on-demand runs need an ENABLED job, so it uses two temporary jobs (created enabled, schedule about
six months away, no retries, deleted on every exit path) and never resumes or runs the production job. It prints
QUALIFIED only when all 18 mandatory checks were reached and passed; anything not reached is listed as NOT RUN.
