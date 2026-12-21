# Careers scanner, Revision 3: keyless Google-hosted pull architecture

21 Dec 2026, updated the same day after the final technical review (section 9). **Local implementation and local tests only.** Nothing was enabled, created, deployed, migrated or billed.
Supersedes the key-based sign-in of Revision 2. PDF policy 1.1.0, the ClamAV engine, Migration D and the candidate and
recruiter screens are unchanged.

## 1. Request sequence

```text
Cloud Scheduler (identity: careers-scanner-trigger)
   | POST /v1/run + Google token; Cloud Run's invoker check admits only this identity
   v
Cloud Run "careers-scanner" (identity: careers-scanner-runtime, no roles, no key)
   | token from the metadata server: audience = the backend address, format=full
   | sent in the header X-Careers-Scanner-Identity (never "Authorization", which the Supabase gateway inspects)
   | 1 poll   ------------------------------>  Supabase function careers-scanner
   |    <- waiting: n                              verifies the token (Google keys, issuer, audience,
   |    n = 0: the run ends; the engine is            expiry, numeric subject, verified e-mail)
   |           never started                       queues failed scans again (< 5 attempts)
   | 2 start ClamAV, wait for verified,            completes interrupted releases itself (max 2)
   |    recent signatures (else: stop, no lease)
   | 3 lease  ------------------------------>  one atomic row update = the lease (300 s)
   |    <- document id, request id, SHA-256,       signs a ticket binding all of them + the identity
   |       size, lease end, 120 s link, ticket     signs a 120 s link to that one quarantined file
   | 4 GET the link (that file only)
   |    size and SHA-256 must match the lease
   | 5 PDF inspection + ClamAV
   | 6 result + ticket ---------------------->  ticket valid, issued to this identity, lease not ended,
   |    <- outcome                                 lease still the current one (claimed atomically, once)
   |                                               answer checked against the ticket's request
   |                                               careers_record_document_checks (Migration D)
   |                                               passed + clean + database agrees:
   |                                               RELEASE here: read quarantine, hash, write staff
   |                                               bucket, read back, mark released, remove quarantine
   v  repeat 3-6, at most 20 documents or until 200 s of the run's 570 s are no longer available
```

**Who releases.** Only the Supabase function `careers-scanner`. The worker has no storage or database access; it never
sees the staff bucket. The release conditions are those of Migration D and are decided by the database.

**A valid Google token is not enough.** It lets the worker poll and lease. A result is recorded only with the ticket
of a lease that is still the current one on the document row. The ticket is an HMAC over document, request, checksum,
size, lease end and the worker's subject; the key is derived inside the function from the platform-provided service
key, so no new secret or stored signing key exists. Accepting a result replaces the lease in the same row update, so a
ticket works once.

## 2. Limits and their reasons

| Limit | Value | Reason |
| --- | --- | --- |
| Documents per run | 20 | At a 15-minute schedule: up to 1,920 a day, far above 1,000 a month; small enough that one run stays inside its budget at the measured local speed (20 documents incl. engine start: 18 s) |
| Run duration | 570 s; Cloud Run timeout 600 s; Scheduler attempt deadline 630 s, no retries | Leaves room for the longest poll (150 s), the worst reviewed engine start (45 s update + 180 s load) or one whole document |
| Per document | 200 s reserve: 10 s download, 36 s both checks (12 + 22 + margin), 150 s report | A document is leased only if all of it still fits in the run. A report includes the release and may take as long as one backend invocation |
| Lease | 300 s | Longer than the 200 s a document can take; ends by itself |
| Download link | 120 s, one object | Used once, immediately after the lease |
| Backend invocation | work stops at 135 s; processing lock 180 s | Supabase documents 150 s wall clock on the Free plan (400 s paid), 150 s idle timeout, 2 s processor time, 256 MB |
| Retry | back-off 15, 30, 60, 120, 240 minutes; failed scans queued again below 5 attempts; nothing after 3 days; database ceiling 12 | Unchanged from Revision 2 and Migration D |
| Overlap | Cloud Run: 1 instance, 1 request; the worker answers a second run "429 busy" without contacting anything; the row lease prevents two holders in any case | Tested W8, P01, S06 |
| Interrupted worker | The lease ends; the next lease request counts one attempt and the document waits for its back-off; a late result is refused | Tested P06. A document that keeps interrupting the worker stops after 5 attempts |
| Interrupted release | Completed by the next poll, without the worker, while the stored pair is under 24 hours old | Tested D06, P09 |
| Backlog | Oldest due first; what does not fit waits for the next run; `waiting` counts at most 10 | A longer backlog needs no change, only more runs |

## 3. Empty polling and signature freshness

The engine is started by the first run that finds a document waiting, never at process start. Tested: W1 (no ClamAV
process, socket, signature update or engine event after an empty run) and S05.

Signatures: (1) baked into the image at build; (2) updated by freshclam when the engine starts, i.e. only when work
exists (bounded, 45 s); (3) updated at most every 3 hours on an instance that stays alive; (4) checked before every
lease: loaded version = files on disk, self-test passed, at most 48 hours old. Otherwise nothing is leased and no
attempt is counted. The backend recomputes the age from the build time.

Image rebuild: **not automated, by recommendation.** An automatic daily rebuild needs a Cloud Build trigger with a
connected source repository and a build identity allowed to deploy to Cloud Run, which is more standing privilege than
the benefit justifies while freshclam runs at every engine start. Cloud Scheduler alone cannot build an image.
Proposed instead: a manual rebuild (runbook step 4 and 5) monthly for base-image patches, and whenever the log shows
`not_ready` with `signatures_stale`. Build identity `careers-scanner-build` (write to the one repository, write logs,
read the source bucket; it cannot deploy). Keep the three newest images, delete older ones. A failed build changes
nothing: the running revision continues, and stale signatures keep every CV in quarantine.

## 4. Database compatibility

**No migration is needed.** Used as installed: `scan_locked_until` (the lease), `scan_next_attempt_at`,
`scan_attempts`, `careers_record_document_checks`, the release update guarded by `careers_guard_document`. Request id
and worker identity are bound by the ticket, not stored. Optional hardening, not proposed now: two columns
(`scan_request_id`, `scan_lease_subject`) so that the database itself, not the function, holds the binding.

## 5. Changed files

| File | Change |
| --- | --- |
| `supabase/staged-functions/_shared/careers/google.ts` | **Deleted** (signed with a service account key) |
| `…/_shared/careers/google-identity.ts` | New: verification of Google identity tokens, bounded key cache, rotation |
| `…/_shared/careers/pull.ts` | New: poll, lease, ticket, result, endpoint logic |
| `…/careers-scanner/index.ts` | New function (third Edge Function, `verify_jwt = false`) |
| `…/_shared/careers/scanner.ts` | Push transport and `processDocument` removed; contract checks unchanged; release step kept as `recordVerdict` + `releaseStoredPair` |
| `…/_shared/careers/housekeeping.ts`, `…/careers-housekeeping/index.ts` | Inspection queue and all scanner settings removed; upload cleanup unchanged |
| `services/careers-scanner/app/identity.py`, `app/worker.py` | New: metadata-server token; the pull run |
| `services/careers-scanner/app/server.py` | `POST /v1/run`; engine started on demand; `/v1/inspect` and `/readyz` closed unless a test switch is set |
| `services/careers-scanner/cloudbuild.yaml` | New: build with a named build identity |
| Tests | `tests/run_pull_tests.py` new; `scanner_contract.ts`, `integration.ts` adapted and extended |

Superseded Revision 2 files: `google.ts`, `scanner.ts`, `housekeeping.ts`, `careers-housekeeping/index.ts`,
`app/server.py`, both READMEs, `.env.example`, `scanner_contract.ts`, `integration.ts`. Unchanged: `policy.py`,
`clam.py`, `conf/`, `Dockerfile`, `requirements.txt`, `careers-apply`, `address.ts`, `apply.ts`, everything under
`database/`. `CAREERS_SCANNER_URL`, `CAREERS_SCANNER_AUDIENCE` and `CAREERS_SCANNER_SA_KEY` no longer exist.

## 6. Cost model (official list prices re-read 21 Dec 2026; nothing measured on Google Cloud)

1 vCPU, 2 GiB, billed per request second: USD 0.000029. Free each month: 180,000 billed seconds at this size.
2,880 polls a month (every 15 minutes). 72 billed seconds per CV (every CV alone in a run with a cold engine start,
plus 20 % retries): pessimistic, since a batch shares one engine start.

**Measured locally:** an empty run takes 0.2 s of process start and under 0.1 s of work. **Not measured:** the hosted
cold start of the container. Three assumptions for an empty poll:

| CVs / month | Empty poll 5 s | 15 s (planning case) | 30 s |
| --- | --- | --- | --- |
| 0 | 8 % of allowance, USD 0.42 without it | 24 %, USD 1.25 | 48 %, USD 2.51 |
| 100 | 12 %, USD 0.63 | 28 %, USD 1.46 | 52 %, USD 2.71 |
| 500 | 28 %, USD 1.46 | 44 %, USD 2.30 | 68 %, USD 3.55 |
| 1,000 | 48 %, USD 2.51 | 64 %, USD 3.34 | 88 %, USD 4.59 |

Expected charge in every cell: USD 0, **if** the free allowance applies as published. Without it, every cell stays
under the USD 5 planning envelope. The envelope would be exceeded only if an empty poll cost more than about 35 s at
1,000 CVs; polling every 30 minutes halves the polling share.

Prices re-read 21 Dec 2026: Cloud Run USD 0.000024 per vCPU-second, USD 0.0000025 per GiB-second, USD 0.40 per
million requests, free each month per billing account 180,000 vCPU-seconds, 360,000 GiB-seconds, 2 million requests
(us-east4 is a Tier 1 region). Cloud Scheduler: 3 jobs free per billing account, then USD 0.10 per job per 31 days; a
paused job counts; this design uses 1 (2 during qualification). Artifact Registry: 0.5 GB free, then about USD 0.10 per
GB per month; one image of an estimated 0.6 to 0.9 GB: USD 0.01 to 0.04. Cloud Build: 2,500 build-minutes free per
month, then USD 0.006 per minute; one build of 5 to 10 minutes: at most USD 0.06. Networking: downloads into Cloud Run
are not charged; requests to Supabase are a few MB. Logging: a few MB against 50 GiB. Supabase: at most about 6,000
function calls a month against 500,000; each CV is read once by the worker and once for release.

The budget alert on the billing account is an alert, not a spending limit. Its scope and currency are printed by
`gcp-preflight.sh`; they are NOT VERIFIED until that script has run.

## 7. Deployment: scripts in `deploy/careers-scanner/` (executed by Elias 21 Dec 2026; results in section 10)

| Script | Where | Changes anything? |
| --- | --- | --- |
| `gcp-preflight.sh` | Google Cloud Shell | No: account, project, billing, budget scope and currency, permissions, existing resources |
| `gcp-deploy.sh` | Google Cloud Shell | Yes: 4 APIs, 3 keyless service accounts, repository, source bucket, image, private service, 1 invoker binding, 1 paused job |
| `supabase-deploy.ps1` | Windows PowerShell (`npx.cmd supabase`) | Yes: deploys the 3 functions, sets 2 identifiers |
| `gcp-qualify.sh` | Google Cloud Shell | Temporary job only; switches qualification mode off at the end |
| `backend-verify.sh` | anywhere (run by Lovable) | No |
| `lovable-storage-link-check.py` | Lovable workspace | One temporary synthetic object in quarantine, removed; bucket empty before and after |
| `gcp-rollback.sh`, `supabase-deploy.ps1 -Rollback` | as above | pause, block, previous revision, delete |

Every resource-changing script checks account, project number and package manifest first, asks for the project ID,
creates only what is missing, stops at the first refusal, and asserts after each IAM step that no key and no public
binding exists. Command flags were checked against the current CLI reference pages (run deploy, builds submit,
scheduler jobs create http, billing budgets list). The scripts were dry-run against a stand-in `gcloud` for their
own logic; Google's behaviour is verified only by running them.

Not automated on purpose: resuming the Scheduler job (activation is a separate decision) and the image cleanup policy.

## 8. Hosted verification required before deployment (status after qualification: section 10)

1. The container builds; image size; cold start, memory and timing at 1 vCPU / 2 GiB; billed seconds of an empty poll.
2. A real metadata-server token: issuer, audience, numeric subject, e-mail and verified flag as the verifier expects.
3. The Supabase gateway passes a non-Supabase bearer token to a function with `verify_jwt = false`.
4. The real signed download link has the form the worker accepts and expires after 120 s.
5. Cloud Scheduler reaches the private service; an unauthenticated call and another identity are refused by Cloud Run.
6. The three bindings in section 7 are accepted without a policy change.
7. Real freshclam update from Cloud Run; behaviour when the update source refuses.
8. The 150 s function limit; end-to-end with fictional PDFs; then the scanner acceptance items already recorded.
9. With temporary database records (NOT prepared for hosted): lease expiry, late-result refusal and interrupted-release
   recovery. The application history is append-only and applications can only be created through the switched-off
   native path, so such records could not be removed again to the baseline. Covered locally (P03, P06, P09, P11, P12,
   S05 to S07) and to be run on hosted with a fictional vacancy in the consolidated acceptance test before launch.

## 9. Final technical review (21 Dec 2026): defects found and corrected

| Area | Finding | Correction | Test |
| --- | --- | --- | --- |
| B | Several simultaneous lease requests could each count an attempt for one ended lease | The request must replace exactly the ended lease it saw | P11 |
| B | A document could be leased from a queue row read before its state changed | The lease update re-checks that the row still awaits a verdict | P11 |
| C | A release recorded by the database whose answer was lost: the staff copy was removed from under a released document | The row is read again; a recorded release is completed; an unconfirmable one leaves the copy for the next run | P12 |
| C | A staff-bucket copy left by an interrupted release stayed for good if the document was then rejected or its results expired | Removed whenever the document is leased again or its ended lease is counted | P11 |
| F | The token travelled in `Authorization`, which the Supabase gateway parses | Own header `X-Careers-Scanner-Identity`; functions deployed with `verify_jwt = false` | W2, P10 |
| G | Every refused caller wrote a log line | At most one line a minute | P10 |
| H | The worker waited 15 s for a poll and 90 s for a report; the backend may take up to 135 s for either | 150 s for both; run 570 s; reserve 200 s | W15 |
| A | A ticket had several accepted spellings (unused bits of its encoding) | One spelling only | P04, T01 |

Reviewed without change. A: the ticket key is derived inside the function from the platform's service key with a
fixed label and used for nothing else; rotating the service key invalidates tickets of at most 300 s, which then count
as one interrupted attempt. B: the database lease stays authoritative across instances, revisions and Scheduler
retries (retries are also switched off). D: signatures are verified before every lease; nothing is leased on any
doubt. E: hosted read-only check on 21 Dec: Migration D revision 1 installed (function checksums equal), vacancy and
history checksums unchanged, 0 applications, 0 documents, 0 stored objects, both buckets private, native applications
off, the backend role holds the table rights the lease uses. G: body read only after verification, 16 KB at most.

Open requirement for the erasure process (not built yet): erasing a document must remove its path from both buckets.

## 10. Hosted deployment and qualification (21 Dec 2026)

Deployment and qualification were run by Elias; the figures below are as he reported them (the raw output was not
seen by Lovable). Lovable ran the endpoint checks and the read-only database baseline itself. Register of what is
installed: `deployment-register.md`.

**Qualification (`gcp-qualify.sh` 3.3): 18 passed, 0 failed, 0 mandatory not run, QUALIFIED.**

| Section 8 item | Hosted result |
| --- | --- |
| 1 Build, cold start, memory, timing | Container built and runs. ClamAV ready in 15.3 s; PDF inspection 0.16 s; whole self-test 18 s. Three empty polls took 0.25, 0.29 and 0.55 s as requests, each with 0 waiting documents and the engine not started. **Container cold start NOT MEASURED** (the three polls most likely reached a running instance). **Container memory NOT MEASURED**: the reported container figures were unavailable, and the process-level figures are not the container's total consumption and must not be used to size it. Image size not recorded |
| 2 Real identity token | PASS: Google RS256 token of the runtime identity verified by the Supabase function; lifetime 3,600 s |
| 3 Token reaches the function | PASS (own header, `verify_jwt = false`) |
| 4 Signed download link | PASS in the storage link check (7 of 7, one synthetic object, removed). The 120 s expiry was not waited for: NOT EXECUTED |
| 5 Scheduler reaches the private service; others refused | PASS for the trigger identity, no credentials and an invalid token. Known exception: project Owner and Editor (deployment register, section 3) |
| 6 Bindings accepted without policy change | PASS: no key, no public binding, no organization policy changed |
| 7 Real signature update | PASS: update confirmed, signature age 13.27 h. Behaviour when the update source refuses: NOT EXECUTED |
| 8 150 s function limit; end to end with fictional PDFs | NOT EXECUTED. Qualification inspected synthetic input inside the container (clean PDF passed and clean; active-content PDF rejected for JavaScript) and leased nothing |
| 9 Lease expiry, late result, interrupted release | NOT EXECUTED on hosted (local only: P03, P06, P09, P11, P12, S05 to S07) |

Endpoint checks by Lovable after deployment (no credential, nothing written): `backend-verify.sh` 8 of 8 (the scanner
function answers 404 without identity, with a non-token, an unsigned token, a token in `Authorization` only, GET and a
40 KB body; housekeeping 404 without its secret; apply 403 from a foreign origin). Database baseline unchanged
(deployment register, section 1).

**Cost after measurement.** Rate USD 0.000029 per billed second, 180,000 seconds free a month, 2,880 polls a month.

| | Seconds a month | Share of allowance | Without the allowance |
| --- | --- | --- | --- |
| Polling, measured request time (0.6 s taken for each poll) | 1,728 | 1 % | USD 0.05 |
| Polling, if every poll also bills a cold start of 5 / 15 / 30 s (NOT MEASURED) | 14,400 / 43,200 / 86,400 | 8 / 24 / 48 % | USD 0.42 / 1.25 / 2.51 |
| Per 100 CVs at the planning figure of 72 s each (measured components: about 18 s including the engine start) | 7,200 | 4 % | USD 0.21 |

Three kinds of figure, kept apart: the request times are measured; whether and how long a cold start is billed for a
poll is not measured; **actual billed consumption has not been read** (the billing report lags by a day or more and
is visible only in the Google Cloud console). The planning case of 15 s per poll therefore stays in force until the
billing report shows otherwise. One-time items of the deployment (one build, the image, the build source) are small
by list price and likewise not yet read from the billing report.

