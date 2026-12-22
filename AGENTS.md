<!-- LOVABLE:BEGIN -->
> [!IMPORTANT]
> This project is connected to [Lovable](https://lovable.dev). Avoid rewriting
> published git history — force pushing, or rebasing/amending/squashing commits
> that are already pushed — as it rewrites history on Lovable's side and the
> user will likely lose their project history.
>
> Commits you push to the connected branch sync back to Lovable and show up in
> the editor, so keep the branch in a working state.
<!-- LOVABLE:END -->

- Careers administrator authentication must use the external backend's built-in identities without an additional profiles table; store authorization roles separately to prevent self-escalation.
- Careers public reads must use an allowlisted projection behind a least-privileged, NOLOGIN-owned SQL function, never the private job/client tables; this keeps confidential data outside the anonymous read path.
- Careers publication authorization, salary validation, immutable first-publication dates and append-only action history must be enforced in database policies/triggers; browser controls alone cannot protect these rules.
- Careers editor approval readiness must compare saved client identity fields before publication; this mirrors the database's separate named-client approval step without weakening its trigger.
- Careers public feeds poll the allowlisted RPC while visible and retain local error boundaries; this updates open vacancy pages without infrastructure changes and preserves the public site on connection failures.
- Careers job history reads append-only events by job ID through authenticated RLS; no UI mutation path may alter audit records.
- Careers candidate applications must run their server-side checks and privileged storage/database access in Supabase Edge Functions, not Netlify or site server code; this keeps Netlify hosting unchanged and the service-role key inside Supabase.
- Careers candidate documents must enter a private quarantine bucket and reach the staff-readable bucket only after a clean scan, with the database refusing any other state and staff downloads going through the logging function; this keeps unverified files away from staff and makes every CV access auditable.
- Careers database proposals must pass the hosted-like local database (migrations run as a non-superuser, with hosted default privileges on schema public) and a rolled-back hosted rehearsal before execution; a plain PostgreSQL run hid a hosted permission defect once.
- Careers migration fingerprints must hash function text with carriage returns removed, sort lines in byte order, and compare a permanent installation only with the hosted rehearsal's own value (docs/careers/migration-b-fingerprint.sql); a line-ending difference once produced a false mismatch.
- Careers recruiter screens must read and change data only through the RecruiterApi supplied by context (real: the staff member's own Supabase session; preview: in-memory fixtures loaded by the dev server only), under the shared `careers-apps` query key; this keeps one authorization path, one refresh after every change, and fictional data out of published builds.
- Careers Edge Function source stays in `supabase/staged-functions/` until Elias authorizes deployment, with its logic in dependency-injected modules under `_shared/careers` tested by `tests/careers/apply/run.sh`; anything under `supabase/functions/` can be deployed to the hosted project automatically.
- Careers scanner service source lives in `services/careers-scanner/` (Python container: `app/`, `conf/`, `tests/`), is never imported by the site or the Edge Functions, and holds no Supabase credential; this keeps the document scanner independently deployable and unable to reach candidate data.
- Careers scanner sign-in is keyless: the worker pulls work from the `careers-scanner` function with the Google-signed identity token of its runtime service account, and every result needs the ticket of its current lease; no service account key, Workload Identity Federation, dedicated Supabase user or stored signing key (organization policy forbids keys, and a token alone must not record a verdict).
- Careers background processes (email, clean-up, retention, backup, reconciliation) run only inside `lockedRun` with the job register, triggered by the scanner worker's parameterless `maintain` call; no second scheduler or database cron, so one keyless trigger and one run record cover everything.
- Careers staff actions that need the backend key (CV download, erasure) go through `careers-staff`, which verifies the caller's own session first; erasure deletes and confirms files before anonymizing and fails closed.
- Careers fictional acceptance vacancies are marked only by the slug prefix `acceptance-test-`: the database keeps them out of the public list (Migration E) and lets no real native vacancy be active beside one (Migration F), `careers-apply` opens them only for a verified Admin session, and staff screens label them and leave them out of counters; no other switch, flag or parameter may grant access, so the marker can only restrict.
- Careers erasures must be recorded in the backup store (`erasure/…`) before any record or file changes, backup exports must come from the single-statement `careers_export_snapshot`, and a recovery loads only an export scrubbed with `recoveryLedger`'s complete ledger; an erasure made after the last export must survive the loss of the database, and an unproven ledger must stop the recovery. Only an Admin's explicit `backup_outage: acknowledged` may erase while the store cannot take the record, the answer then says `pending`, and the next backup run writes the record; a privacy request must not wait indefinitely on an outage.
- Careers backup settings go through `backupSetup` (trimmed, strictly validated, key exactly 32 bytes), and a missing or invalid set-up is a failed run with its reason in the run register, read through `outcome`; a run with nothing done once passed as a successful backup.
