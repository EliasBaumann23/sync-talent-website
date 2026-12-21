# Atlas Careers Scanner: deployment, qualification, rollback

NOT EXECUTED. Run only after the consolidated deployment plan is approved. Design: `REVISION-3.md` (package) or
`docs/careers/scanner-revision-3.md` (repository).

## Owner steps (three, about 20 minutes, most of it waiting)

1. **Google Cloud Shell** (console.cloud.google.com, the `>_` button; signed in with the sync-talent.io account).
   Upload the package zip (three-dot menu, Upload), then:
   ```bash
   unzip -q careers-scanner-stage-4.2b-rev3.1.zip && cd careers-scanner-stage-4.2b-rev3.1/deploy/careers-scanner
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

`bash gcp-rollback.sh pause | block | previous | delete` and `supabase-deploy.ps1 -Rollback`. Any one of: pausing the
job, removing the invoker binding, or removing the Supabase settings stops all processing; CVs then stay in quarantine.
