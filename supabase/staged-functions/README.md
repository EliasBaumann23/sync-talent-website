# Staged Edge Functions

**Stage 4.2B revision 3 (21 Dec 2026): differs from the deployed version 1.** Not deployed. Caller address from `cf-connecting-ip` only (`address.ts`); the inspection queue is pulled by the private worker through the new function `careers-scanner` (`google-identity.ts`, `pull.ts`), which verifies the worker's Google-signed identity token (header `X-Careers-Scanner-Identity`) and binds every result to a lease ticket; no service account key exists (`google.ts` removed). Details: `docs/careers/scanner-revision-3.md`.

Source for the candidate-application backend (Stage 4.1). It lives outside `supabase/functions/` on purpose, so that
nothing can deploy it by accident. Deployment needs Elias's explicit authorization (Stage 4.2) and then consists of:
moving `careers-apply`, `careers-housekeeping`, `careers-scanner` and `_shared` into `supabase/functions/`, adding the block below to
`supabase/config.toml`, setting the secrets, and creating the two private buckets.

```toml
[functions.careers-apply]
verify_jwt = false   # public endpoint: no candidate accounts; protected by Turnstile, request limits and the database rules
[functions.careers-housekeeping]
verify_jwt = false   # internal endpoint: refuses every call without the CAREERS_CRON_SECRET header
[functions.careers-scanner]
verify_jwt = false   # internal endpoint: refuses every call without a verified Google identity token of the one worker account
```

| Secret / variable | Used by | Purpose |
| --- | --- | --- |
| `SUPABASE_URL`, `SUPABASE_SERVICE_ROLE_KEY` | both | Provided by the platform. The key never leaves the functions. |
| `CAREERS_TURNSTILE_SECRET` | careers-apply | Turnstile secret key. Missing or a Cloudflare dummy key: every start is refused. |
| `CAREERS_ALLOWED_HOSTNAMES` | careers-apply | Comma list, e.g. `sync-talent.io,www.sync-talent.io`; the Turnstile result must name one of them. |
| `CAREERS_ALLOWED_ORIGINS` | careers-apply | Comma list of site origins allowed to call the endpoint from a browser. |
| `CAREERS_LIMIT_KEY` | careers-apply | Random 32+ characters; keys the hashes used as request-limit counters (no address is stored). |
| `CAREERS_LIMITS` | careers-apply | Optional JSON overriding the default limits in `_shared/careers/config.ts`. |
| `CAREERS_CRON_SECRET` | careers-housekeeping | Random 32+ characters, sent by the scheduler in the `x-careers-cron` header. |
| `CAREERS_SCANNER_SUBJECT`, `CAREERS_SCANNER_EMAIL` | careers-scanner | The worker's service account: numeric unique ID and e-mail. Identifiers, not secrets. Either unset or malformed: every request is answered like a missing function and no document is ever leased or released (fail closed). |

Buckets (both private, 10 MB limit, `application/pdf` only): `careers-cv-quarantine`, `careers-cv`. No storage policy
is created for either: only the service key, inside these functions, can read or write them.

Everything in `_shared/careers` is plain TypeScript with injected dependencies, so the same code runs in the isolated
tests (`tests/careers/apply/run.sh`) against the local database with a mocked file store, bot check and scanner.

**Requires Migration D** (`docs/careers/proposed-applications-migration-d.sql`, proposal, not installed): this revision
submits the two positive results only as the pair of one inspection, compares the database's answer with that
inspection's verdict before releasing, and inspects a stored pair again after 24 hours. The isolated tests apply
Migration D from `docs/careers` until it is installed.
