# Careers scanner — private PDF inspection + ClamAV (Stage 4.2B, revision 3: keyless pull worker)

**Status: source and tests only. Not built as a container, not deployed, no Google Cloud resource exists.**
Nothing here may be provisioned without Elias's explicit authorization.

## What it does
`POST /v1/inspect` receives one PDF (≤ 10,485,760 bytes) with three headers: `X-Request-Id`, `X-Document-Id` (opaque
UUIDs) and `X-Content-Sha256`. It recomputes the checksum from the received bytes, runs both checks, and answers with two
independent results bound to that checksum, the size, both identifiers, the policy version, engine versions, the
signature version/build time/age and a timestamp. `GET /readyz` is held open while the engine loads.
It has no Supabase credential, stores nothing, cannot move or release a file, and logs identifiers and result codes only.
The backend (`supabase/staged-functions/_shared/careers/scanner.ts`) reads at most 16,384 bytes of the answer and rejects
any answer that is incomplete, for another request/document/checksum, older than 10 minutes, from another policy version
than `1.1.0`, self-contradictory (passed with reasons, rejected without, clean with an error code, wrong `retryable`), or
"clean" on signatures whose age — **calculated by the backend from `built_at`**, the service's figure is only
cross-checked — exceeds 48 h. The database then decides the release.

## PDF policy 1.1.0 (`app/policy.py`)
Decided on the bytes only (file name, extension and declared type are ignored). Parsed by qpdf; never rendered, repaired
or rewritten. Every object is visited, including objects inside compressed object streams.

| Rejected (reason code) | |
| --- | --- |
| `not_pdf`, `empty`, `too_large`, `malformed`, `structure_errors` | not starting with `%PDF-`; damaged files are refused, not repaired |
| `encrypted` | any password or encryption, including "restrictions only" |
| `javascript`, `launch_action`, `remote_action`, `embedded_goto`, `form_action`, `prohibited_action` | only `GoTo` and `URI` actions are allowed, along the whole `/Next` chain (`/A` and `/PA`) |
| `automatic_action` | anything that runs by itself: every `/AA`; an open action (or anything chained to it) other than an internal destination — a web address may only be opened by a click |
| `unsafe_link` | link schemes other than http, https, mailto, tel; a document base address that is not http(s) |
| `embedded_file`, `file_reference`, `external_stream`, `postscript` | attachments, portfolios, file specifications |
| `xfa_form`, `interactive_form`, `rich_media` | XFA, any form field or widget, RichMedia, Screen, Movie, Sound, 3D |
| `excessive_decompression`, `too_many_objects`, `too_many_pages`, `excessive_nesting`, `unsupported_filter`, `undecodable_stream`, `resource_limit` | > 64 MB per stream or 192 MB in total **decoded**, an image side > 30,000 px, > 50,000 objects, > 200 pages, nesting > 40, > 10 s processor time |

Allowed: text, embedded fonts, images, clicked links (web, mail, phone, internal), bookmarks, tags, comments, page
transitions, an open action that is an internal destination, an empty form dictionary, an http(s) base address.

**Decoded-size accounting (one rule for every stream).** What counts is the size after *all* filters. General filters
(Flate, ASCII85, ASCIIHex, RunLength) are decoded with a hard output limit. Image codecs (JPEG, JPEG 2000, fax, JBIG2) are
never run: a general filter in front of them is decoded under the same limit, then the decoded image size is calculated
from the image's own header (JPEG frame header, JPEG 2000 `ihdr`/`SIZ`) and the image dictionary, the larger wins. An
image codec must be the last filter; two codecs, a codec that is not last, or LZW in front of a codec → `unsupported_filter`;
a JPEG filter on data without a JPEG frame header → `undecodable_stream`.
Consequence to confirm with real-world CVs: colour scans at 300 dpi count 26 MB per A4 page, so **more than seven such
pages are refused** (greyscale: 22 pages; 200 dpi colour: 16). The total is one constant (`MAX_TOTAL_STREAM_BYTES`).

**Remaining limitations (not inspected).** Image *pixel data* is never decoded: a malformed JPEG/JPEG 2000/JBIG2/fax
body behind a valid header is not detected here (ClamAV and the reader's own decoder are the remaining defences).
For fax and JBIG2 images, and JPEG 2000 without a readable header, the size comes from the dictionary only (4 components
assumed for JPEG 2000). Inline images inside page content, ICC colour profiles and soft masks are counted as streams but
not analysed. **Fonts are not parsed at all** (TrueType/OpenType/Type 1/CFF programs, hinting instructions, CMaps): only
their decoded size is bounded. Content-stream operators are checked for syntax by qpdf, not for meaning.
Compatibility limits: password-protected or restricted PDFs, fillable forms, portfolios, PDFs with attachments (PDF/A-3)
and slightly damaged files are refused; the candidate must export a normal PDF.
A wall-clock timeout or a crash of the inspection process is an **error** (retryable), never a pass.

## ClamAV
ClamAV 1.5.5 (official image `clamav/clamav-debian:1.5.5_base`, pinned by digest). One private `clamd` on a unix socket.
Limits in `conf/clamd.conf`; reaching one is reported as `scan_incomplete` (error), never clean.
Signatures: baked in at build (verified by freshclam), updated at every start, then at most once per 3 h — and only
inside `GET /readyz`, never while a document is processed.
**Ready means usable signatures, not a running process.** `/readyz` answers 200 only when (1) clamd reports the daily
version that is on disk, (2) that version passed the **self-test** after its (re)load — the standard harmless antivirus
test string is detected *and* a harmless buffer is clean — and (3) its build time is ≤ 48 h old. Otherwise 503 with
`signatures_stale` / `signatures_not_loaded` / `signatures_not_verified` / `signatures_unavailable`; a reload that was
only *requested* counts for nothing. With unusable signatures `POST /v1/inspect` answers 503 **without reading the
document and without any verdict**; the backend then records nothing and **counts no attempt** (also for 429 busy), and
its queue leases no document until `/readyz` is 200. While unusable, an update is retried at most every 5 minutes.
Not verified by the service: the `main` and `bytecode` versions clamd has loaded (clamd reports only `daily`).
Known consequence: if ClamAV publishes nothing for more than 48 h, every CV waits in quarantine.
Recommended: rebuild the image daily (Cloud Build trigger + Cloud Scheduler) so a cold start downloads at most one small update.

## Time limits, inner to outer (every default is also the maximum; configuration can only shorten)
| Layer | Limit |
| --- | --- |
| PDF inspection child | 10 s processor (kernel), 12 s wall clock |
| ClamAV scan | clamd stops at 20 s (`MaxScanTime`); the service waits 22 s |
| `POST /v1/inspect` in the service | body 8 s in total + engine wait 2 s + 12 + 22 = 44 s ≤ **45 s budget**; a step that no longer fits is not started (error, retryable) |
| `GET /readyz` in the service | engine wait 36 s, or update 12 s + reload and verification 20 s + self-test ≈ 2 s ≤ **38 s budget** |
| Edge Function → service | inspect call 50 s, readiness wait 40 s in total, identity token 8 s |
| Cloud Run request timeout | 60 s (`--timeout 60`) |
| Edge Function run | database calls 8 s, storage calls 10 s each; no document is started unless 76 s remain, no release unless 48 s remain; all work ends at **135 s** |
| Platform limit for one function invocation | 150 s assumed — **confirm for the hosted plan** |
| Database run lock / per-document lease | 180 s / 300 s: both outlive the invocation, so runs cannot overlap |
| Startup (background, outside any request) | signature update 45 s, engine load up to 180 s |

**Need hosted measurements before production:** the platform's real invocation limit; engine load time on 1 vCPU (10 s
locally — if it exceeds 36 s, the first readiness call of a cold start returns "warming" and the next run continues);
signature update and reload times; transfer time of a 10 MB document from Supabase to Cloud Run (8 s allowed); identity
token exchange; storage call times.

**Reuse of stored results (Migration D).** If both results were stored but the release step was interrupted, the
release is completed later **without a second inspection, for at most 24 hours** after the older of the two results
(`MAX_REUSED_RESULT_AGE_MS`; the database enforces the same period at release, at the real time after every lock wait).
The signatures behind such a release can therefore be up to 48 + 24 = 72 h old at the moment of release. An older pair
is inspected again: the database withdraws it and stores the results of the fresh inspection. Retries still end three
days after submission.

**One inspection, one pair (Migration D).** The backend submits "passed" and "clean" only together, from one validated
answer; a positive result beside an incomplete one is not submitted. Negative results are always submitted and replace
a stored, unreleased pair. After recording, the backend compares what the database stored with the verdict of this
inspection and releases nothing on any difference.

## Pull worker and authentication (revision 3; nothing created)

Architecture, limits, cost model and the deployment runbook: `docs/careers/scanner-revision-3.md` (in the package:
`REVISION-3.md`). In short: Cloud Scheduler calls `POST /v1/run` (Cloud Run admits only the scheduler's identity); the
worker asks the Supabase function `careers-scanner` for work, presenting (in the header `X-Careers-Scanner-Identity`) a Google-signed identity token that the
platform's metadata server issues for the service account the container runs as (`app/identity.py`). **No service
account key, no Workload Identity Federation, no stored signing key and no Supabase credential exists in this service.**
The engine is started only when a document is waiting (`app/worker.py`). The endpoints `/v1/inspect` and `/readyz`
described above answer 404 unless `SCANNER_DIRECT_API=1`, which only the local tests set; the readiness rules are the
same and are applied before every lease.

Deployment scripts: `deploy/careers-scanner/`. Hosted qualification: `POST /v1/qualify` exists only while `SCANNER_QUALIFY=1` (synthetic input, no lease).

Settings: `SCANNER_BACKEND_URL` (required; only `https://<project>.supabase.co/functions/v1/careers-scanner` is
accepted; also the token audience). Test-only, never in production: `SCANNER_DIRECT_API`, `SCANNER_TEST_LOCAL_BACKEND`,
`GCE_METADATA_HOST`.

## Tests (fictional documents only)
`tests/run_pull_tests.py SIGNATURE_DIR` — the pull worker (15 checks; mock backend and mock metadata server, real ClamAV).
`tests/run_local.sh` — complete suite: real qpdf, real ClamAV, real signatures. `tests/run_revision_tests.py SIGNATURE_DIR`
— only the review corrections (16 checks: policy regressions, readiness and signature verification, time limits).
Backend: `tests/careers/apply/scanner_contract.ts` (10 checks, no database) and `tests/careers/apply/run.sh` (integration;
S05/S06 use this service when `REAL_SCANNER_URL` and `SCANNER_CORPUS` are set).

## Manual deployment

See section 7 of `docs/careers/scanner-revision-3.md`. Documentation only, not executed.

## Mandatory before production (none done)
Container build and image size; cold start, memory and timing on Cloud Run with 1 vCPU / 2 GiB; a real signature update
at start and the 3-hourly refresh + reload; the real identity-token exchange and a 403 for unauthenticated calls; hosted
end-to-end through `careers-housekeeping`; a corpus of real-world exports (Word, Google Docs, LibreOffice, macOS, Canva,
LinkedIn, scanners) for false rejections; public malicious-PDF samples for misses; privacy review of the region.
