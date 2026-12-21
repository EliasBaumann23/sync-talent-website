# Deploying Package 5 (Edge Functions)

Not authorized yet. See `docs/careers/package-5.md` for scope, tests and the settings to enter first.

| File | Run by | Changes the hosted project |
| --- | --- | --- |
| `supabase-deploy-package5.ps1` | Elias, PowerShell | Yes: deploys four functions, after saving the current three to `%USERPROFILE%\atlas-supabase-backup-before-package5` |
| `supabase-deploy-package5.ps1 -Rollback` | Elias | Yes: removes `careers-staff`, redeploys the three saved functions |
| `backend-verify-package5.sh` | Lovable or Elias | No |

The script sets no secret. Enter settings with `npx supabase secrets set NAME=value --project-ref whshftshatlasonqjsxe --yes`
in your own terminal. The scanner container must be rebuilt afterwards (`deploy/careers-scanner/gcp-deploy.sh`): the worker
now asks the backend to run due maintenance at the end of each run. The Scheduler stays paused.
