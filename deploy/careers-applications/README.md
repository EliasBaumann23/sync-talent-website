# Deploying Package 5 and running Package 6

Not authorized yet. Overview, status of every script and the owner checklist: `docs/careers/package-6.md`.

| File | Run by | Changes the hosted project |
| --- | --- | --- |
| `supabase-deploy-package5.ps1` | Elias, PowerShell | Yes: saves the current three functions to `%USERPROFILE%\atlas-supabase-backup-before-package5`, deploys four, sets the public Turnstile site key, compares the deployed source with this package |
| `supabase-deploy-package5.ps1 -VerifyOnly` | Elias | No: source comparison only |
| `supabase-deploy-package5.ps1 -Rollback` | Elias | Yes: removes `careers-staff`, redeploys the three saved functions |
| `backend-verify-package5.sh` | Lovable or Elias | No |
| `acceptance/acceptance.ts`, `acceptance-setup.sql`, `acceptance-teardown.sql`, `acceptance_browser.py`, `make_fixtures.sh` | Lovable | Yes, with fictional data, only with the Package 6 authorization |
| `../careers-scanner/gcp-acceptance-pump.sh` | Elias, Cloud Shell | Temporary Scheduler job only; production job stays paused |

The deployment script sets one setting, `CAREERS_TURNSTILE_SITE_KEY` (public value `0x4AAAAAAG2tq1nDwaUu-rMR`). The
Turnstile secret, the hostname list and all other settings are not touched. Settings for email and backup are entered
by Elias himself (`docs/careers/email-and-backup-accounts.md`).

Local simulation of the whole acceptance sequence: `bash tests/careers/acceptance/run_local.sh` (never contacts hosted).
