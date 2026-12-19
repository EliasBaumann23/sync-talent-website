# Careers scanner — private PDF inspection + ClamAV (Stage 4.2B)

**Status: source and tests only. Not built as a container, not deployed, no Google Cloud resource exists.**
Nothing here may be provisioned without Elias's explicit authorization.

## What it does
`POST /v1/inspect` receives one PDF (≤ 10,485,760 bytes) with three headers: `X-Request-Id`, `X-Document-Id` (opaque
UUIDs) and `X-Content-Sha256`. It recomputes the checksum from the received bytes, runs both checks, and answers with two
independent results bound to that checksum, the size, both identifiers, the policy version, engine versions, the
signature version/build time/age and a timestamp. `GET /readyz` is held open while the engine loads.
It has no Supabase credential, stores nothing, cannot move or release a file, and logs identifiers and result codes only.
The backend (`supabase/staged-functions/_shared/careers/scanner.ts`) rejects any answer that is incomplete, for another
request/document/checksum, older than 10 minutes, or "clean" on signatures older than 48 h or without a version; the
database then decides the release.

## PDF policy 1.0.0 (`app/policy.py`)
Decided on the bytes only (file name, extension and declared type are ignored). Parsed by qpdf; never rendered, repaired
or rewritten. Every object is visited, including objects inside compressed object streams.

| Rejected (reason code) | |
| --- | --- |
| `not_pdf`, `empty`, `too_large`, `malformed`, `structure_errors` | not starting with `%PDF-`; damaged files are refused, not repaired |
| `encrypted` | any password or encryption, including "restrictions only" |
| `javascript`, `automatic_action`, `launch_action`, `remote_action`, `embedded_goto`, `form_action`, `prohibited_action` | only `GoTo` and `URI` actions are allowed, along the whole `/Next` chain |
| `unsafe_link` | link schemes other than http, https, mailto, tel |
| `embedded_file`, `file_reference`, `external_stream`, `postscript` | attachments, portfolios, file specifications |
| `xfa_form`, `interactive_form`, `rich_media` | XFA, any form field or widget, RichMedia, Screen, Movie, Sound, 3D |
| `excessive_decompression`, `too_many_objects`, `too_many_pages`, `excessive_nesting`, `unsupported_filter`, `undecodable_stream`, `resource_limit` | > 64 MB per stream or 192 MB in total decoded, > 50,000 objects, > 200 pages, nesting > 40 |

Allowed: text, embedded fonts, images (JPEG, JPEG 2000, fax and JBIG2 image data is accepted without being decoded),
ordinary links, bookmarks, tags, comments, page transitions, an open-action that is a plain destination, an empty form dictionary.
Compatibility limits: password-protected or restricted PDFs, fillable forms, portfolios, PDFs with attachments (PDF/A-3)
and slightly damaged files are refused; the candidate must export a normal PDF. Fonts are not analysed.
A wall-clock timeout or a crash of the inspection process is an **error** (retryable), never a pass.

## ClamAV
ClamAV 1.5.5 (official image `clamav/clamav-debian:1.5.5_base`, pinned by digest). One private `clamd` on a unix socket.
Limits in `conf/clamd.conf`; reaching one is reported as `scan_incomplete` (error), never clean.
Signatures: baked in at build (verified by freshclam), updated at every start (two attempts, 45 s), then at most once per
3 h on a running instance followed by a reload. "Clean" is reported only if the loaded daily version equals the files on
disk and its **build time is ≤ 48 h old**; otherwise `signatures_stale` / `signatures_not_loaded` / `signatures_unavailable`.
Known consequence: if ClamAV publishes nothing for more than 48 h, every CV waits in quarantine.
Recommended: rebuild the image daily (Cloud Build trigger + Cloud Scheduler) so a cold start downloads at most one small update.

## Authentication (design; nothing created)
Cloud Run "require authentication" (IAM), no public access. Supabase does **not** provide a Google workload identity, and
its functions cannot present an OIDC token that Workload Identity Federation could trust without adding a sign-in account
and its password — more moving parts, still a stored secret. Chosen mechanism: a dedicated service account whose **only**
permission is `roles/run.invoker` on this one service; its key is stored only as the Supabase secret
`CAREERS_SCANNER_SA_KEY`; `google.ts` signs a 5-minute assertion and exchanges it at `https://oauth2.googleapis.com/token`
for a Google-signed identity token (~1 h, audience = the service URL). Trade-off: one long-lived key to protect and rotate
(every 90 days; revocable at once). The exchange is tested against a mocked endpoint only — **verify the real exchange at setup.**

## Tests (fictional documents only)
`tests/run_local.sh` — real qpdf, real ClamAV, real signatures (22 checks). Backend integration: `tests/careers/apply/run.sh`
in the repository (40 checks; S05/S06 use this service when `REAL_SCANNER_URL` and `SCANNER_CORPUS` are set).

## Manual deployment (Windows PowerShell) — DOCUMENTATION ONLY, NOT EXECUTED, needs billing approval
Check each flag with `gcloud <command> --help` first; these commands were not run.
```powershell
$P = "<project-id>"; $R = "us-east4"; $TAG = (Get-Date -Format "yyyyMMdd-HHmm")
gcloud config set project $P
gcloud services enable run.googleapis.com artifactregistry.googleapis.com cloudbuild.googleapis.com
gcloud artifacts repositories create careers --repository-format=docker --location=$R
gcloud builds submit --tag "$R-docker.pkg.dev/$P/careers/careers-scanner:$TAG" .          # run inside this folder
gcloud iam service-accounts create careers-scanner-runtime --display-name "Careers scanner runtime (no roles)"
gcloud iam service-accounts create careers-scanner-invoker --display-name "Careers scanner caller (invoke only)"
gcloud run deploy careers-scanner --image "$R-docker.pkg.dev/$P/careers/careers-scanner:$TAG" --region $R `
  --no-allow-unauthenticated --service-account "careers-scanner-runtime@$P.iam.gserviceaccount.com" `
  --cpu 1 --memory 2Gi --concurrency 1 --min-instances 0 --max-instances 1 --timeout 60 --cpu-boost --execution-environment gen2
gcloud run services add-iam-policy-binding careers-scanner --region $R `
  --member "serviceAccount:careers-scanner-invoker@$P.iam.gserviceaccount.com" --role roles/run.invoker
$URL = gcloud run services describe careers-scanner --region $R --format "value(status.url)"
gcloud iam service-accounts keys create "$env:TEMP\scanner-key.json" --iam-account "careers-scanner-invoker@$P.iam.gserviceaccount.com"
supabase secrets set --project-ref whshftshatlasonqjsxe CAREERS_SCANNER_URL=$URL CAREERS_SCANNER_AUDIENCE=$URL "CAREERS_SCANNER_SA_KEY=$(Get-Content "$env:TEMP\scanner-key.json" -Raw)"
Remove-Item "$env:TEMP\scanner-key.json"
gcloud billing budgets create --billing-account <billing-id> --display-name "careers-scanner" --budget-amount 5USD `
  --threshold-rule percent=0.5 --threshold-rule percent=0.9 --threshold-rule percent=1.0        # an alert only: it does not stop spending
```
Then: deploy the staged functions (separate authorization), confirm an unauthenticated call to `$URL/readyz` gets 403, and run the hosted checks below.
Rollback: `supabase secrets unset CAREERS_SCANNER_URL` (no scanner ⇒ nothing is inspected or released), or
`gcloud run services update-traffic careers-scanner --region $R --to-revisions <previous>=100`.
Shutdown: `gcloud run services delete careers-scanner --region $R`; delete the invoker key and both service accounts; delete the repository.

## Mandatory before production (none done)
Container build and image size; cold start, memory and timing on Cloud Run with 1 vCPU / 2 GiB; a real signature update
at start and the 3-hourly refresh + reload; the real identity-token exchange and a 403 for unauthenticated calls; hosted
end-to-end through `careers-housekeeping`; a corpus of real-world exports (Word, Google Docs, LibreOffice, macOS, Canva,
LinkedIn, scanners) for false rejections; public malicious-PDF samples for misses; privacy review of the region.
