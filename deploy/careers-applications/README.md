# Deploying Package 5 and running Package 6

Not authorized yet. Overview, status of every script and the owner checklist: `docs/careers/package-6.md`.

| File | Run by | Changes the hosted project |
| --- | --- | --- |
| `supabase-deploy-package5.ps1` | Elias, PowerShell | Yes: saves the current three functions to `%USERPROFILE%\atlas-supabase-backup-before-package5`, deploys four, sets the public Turnstile site key, compares the deployed source with this package in both directions (every required file incl. indirectly imported modules; nothing unexpected) |
| `supabase-deploy-package5.ps1 -VerifyOnly` | Elias | No: source comparison only |
| `supabase-deploy-package5.ps1 -Rollback` | Elias | Yes: removes `careers-staff`, redeploys the three saved functions, and reports success only after verifying both |
| `backend-verify-package5.sh` | Lovable or Elias | No |
| `acceptance/acceptance.ts`, `acceptance-setup.sql`, `acceptance-teardown.sql`, `acceptance_browser.py`, `make_fixtures.sh` | Lovable | Yes, with fictional data, only with the Package 6 authorization |
| `acceptance/acceptance-emergency-stop.sql` | Lovable or Elias (SQL editor) | Containment only: native applications off, fictional vacancies closed, temporary staff deactivated. Never refuses; run it whenever the acceptance run fails or is interrupted |
| `acceptance/acceptance-recover.sql`, `acceptance.ts contained`, `acceptance.ts cleanup` | Lovable | Clean-up after an emergency stop |
| `../careers-scanner/gcp-acceptance-pump.sh` | Elias, Cloud Shell | Temporary Scheduler job only; production job stays paused |

The deployment script sets one setting, `CAREERS_TURNSTILE_SITE_KEY` (public value `0x4AAAAAAG2tq1nDwaUu-rMR`). The
Turnstile secret, the hostname list and all other settings are not touched. Settings for email and backup are entered
by Elias himself (`docs/careers/email-and-backup-accounts.md`).

Package 6 remediation (22 Dec 2026): `gcp-operator.sh` (scheduler, records, events, start, restore, stop, drill), `recovery-drill.sh`, `acceptance/acceptance-targeted.ts`. Sequence, rollback and status: `docs/careers/package-6-remediation.md`. To return to the functions deployed on 22 Dec, deploy from that package's folder; `-Rollback` returns to the state before Package 5.

Local simulation of the whole acceptance sequence: `bash tests/careers/acceptance/run_local.sh` (never contacts hosted).

Migrations E and F must be installed before the deployment. Tests of these scripts: `tests/careers/deploy/run.sh` (stand-in CLI), `tests/careers/acceptance/run_interruptions.sh` (eight interruption scenarios, local simulation).

Final execution phase (22 Dec 2026): `mfa-qualify.ts` with `mfa-qualify-open.sql` and `mfa-qualify-close.sql` (hosted qualification of two-step enforcement; changes hosted, needs authorization; `status` and `selftest` are read-only). Sequence: `docs/careers/final-execution-package.md`.
