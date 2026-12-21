# Careers scanner, Revision 3: keyless Google-hosted pull architecture

21 Dec 2026. **Local implementation and local tests only.** Nothing was enabled, created, deployed, migrated or billed.
Supersedes the key-based sign-in of Revision 2. PDF policy 1.1.0, the ClamAV engine, Migration D and the candidate and
recruiter screens are unchanged.

## 1. Request sequence

```text
Cloud Scheduler (identity: careers-scanner-trigger)
   | POST /v1/run + Google token; Cloud Run's invoker check admits only this identity
   v
Cloud Run "careers-scanner" (identity: careers-scanner-runtime, no roles, no key)
   | token from the metadata server: audience = the backend address, format=full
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
   v  repeat 3-6, at most 20 documents or until 140 s of the run's 540 s are no longer available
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
| Run duration | 540 s; Cloud Run timeout 600 s | Leaves room for the worst reviewed engine start (45 s update + 180 s load) plus one whole document |
| Per document | 140 s reserve: 10 s download, 36 s both checks (12 + 22 + margin), 90 s report | A document is leased only if all of it still fits in the run |
| Lease | 300 s | Longer than the 140 s a document can take; ends by itself |
| Download link | 120 s, one object | Used once, immediately after the lease |
| Backend invocation | work stops at 135 s; processing lock 180 s | The platform limit is 150 s (to be confirmed hosted) |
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

## 6. Cost model (list prices recorded 17 Dec 2026, not re-read; nothing measured on Google Cloud)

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

Other items: Cloud Scheduler, 1 job (free allowance: 3 jobs per billing account, from memory); image storage about
USD 0 to 0.08 (three images, estimate); builds: one manual build a month, minutes inside the free allowance;
signature download and CV download into Cloud Run: inbound, not charged; outbound requests to Supabase: a few MB;
logs: a few MB against 50 GiB. Supabase side: at most about 6,000 function calls a month; each CV is read once by the
worker and once for release (1 to 2 GB at 1,000 CVs of 1 MB against 5 GB on Free; exceeded at 10 MB each, as recorded).

## 7. Deployment runbook — DOCUMENTATION ONLY, NOT EXECUTED

Each step needs Elias's authorization. No organization policy is changed. Flags are written from knowledge of the
CLI and must be checked against `--help` when executed. If any binding is refused by a policy: stop and report.

```powershell
$P="sync-talent-atlas-scanner"; $R="us-east4"; $REF="whshftshatlasonqjsxe"
$SA="$P.iam.gserviceaccount.com"; $BACKEND="https://$REF.supabase.co/functions/v1/careers-scanner"
# 1 APIs (four)
gcloud services enable run.googleapis.com artifactregistry.googleapis.com cloudbuild.googleapis.com cloudscheduler.googleapis.com --project $P
# 2 Identities: no keys are created for any of them, ever
gcloud iam service-accounts create careers-scanner-runtime --project $P --display-name "Careers scanner: runs the container (no roles)"
gcloud iam service-accounts create careers-scanner-trigger --project $P --display-name "Careers scanner: may start a run"
gcloud iam service-accounts create careers-scanner-build   --project $P --display-name "Careers scanner: builds the image"
# 3 Image repository and source bucket, with the build identity's three permissions
gcloud artifacts repositories create careers --repository-format docker --location $R --project $P
gcloud artifacts repositories add-iam-policy-binding careers --location $R --project $P --member "serviceAccount:careers-scanner-build@$SA" --role roles/artifactregistry.writer
gcloud projects add-iam-policy-binding $P --member "serviceAccount:careers-scanner-build@$SA" --role roles/logging.logWriter --condition None
gcloud storage buckets create "gs://$P-build-source" --project $P --location $R --uniform-bucket-level-access
gcloud storage buckets add-iam-policy-binding "gs://$P-build-source" --member "serviceAccount:careers-scanner-build@$SA" --role roles/storage.objectViewer
# 4 Build (from the unpacked package, folder "scanner")
$IMAGE="$R-docker.pkg.dev/$P/careers/careers-scanner:$(Get-Date -Format yyyyMMdd-HHmm)"
gcloud builds submit scanner --project $P --region $R --config scanner/cloudbuild.yaml --substitutions "_IMAGE=$IMAGE" `
  --service-account "projects/$P/serviceAccounts/careers-scanner-build@$SA" --gcs-source-staging-dir "gs://$P-build-source/source"
# 5 Service: private, one instance, the runtime identity named explicitly
gcloud run deploy careers-scanner --project $P --region $R --image $IMAGE --service-account "careers-scanner-runtime@$SA" `
  --no-allow-unauthenticated --ingress all --cpu 1 --memory 2Gi --concurrency 1 --min-instances 0 --max-instances 1 --timeout 600 `
  --cpu-boost --execution-environment gen2 --set-env-vars "SCANNER_BACKEND_URL=$BACKEND"
gcloud run services add-iam-policy-binding careers-scanner --project $P --region $R --member "serviceAccount:careers-scanner-trigger@$SA" --role roles/run.invoker
$URL = gcloud run services describe careers-scanner --project $P --region $R --format "value(status.url)"
$SUB = gcloud iam service-accounts describe "careers-scanner-runtime@$SA" --project $P --format "value(uniqueId)"
# 6 Supabase (hosted change; Migration D must be installed): copy careers-apply, careers-housekeeping, careers-scanner and
#   _shared into supabase/functions, add the three verify_jwt = false entries, then
supabase functions deploy careers-apply --project-ref $REF; supabase functions deploy careers-housekeeping --project-ref $REF; supabase functions deploy careers-scanner --project-ref $REF
supabase secrets set --project-ref $REF "CAREERS_SCANNER_SUBJECT=$SUB" "CAREERS_SCANNER_EMAIL=careers-scanner-runtime@$SA"   # identifiers, not secrets
# 7 Scheduler job, created paused; one run on demand for the hosted verification
gcloud scheduler jobs create http careers-scanner-poll --project $P --location $R --schedule "*/15 * * * *" --time-zone "Etc/UTC" `
  --uri "$URL/v1/run" --http-method POST --oidc-service-account-email "careers-scanner-trigger@$SA" --oidc-token-audience $URL `
  --attempt-deadline 620s --max-retry-attempts 0
gcloud scheduler jobs pause careers-scanner-poll --project $P --location $R
gcloud scheduler jobs run   careers-scanner-poll --project $P --location $R
# 8 Later: resume = activation (separate approval). Rollback: gcloud run services update-traffic careers-scanner --to-revisions <previous>=100
#   Stop everything at once: pause the job, or remove the run.invoker binding, or unset CAREERS_SCANNER_SUBJECT.
```

**Roles of the person deploying** (project level, for the setup): Owner, or Service Usage Admin, Service Account
Admin, Service Account User on the three identities, Cloud Run Admin, Artifact Registry Admin, Cloud Build Editor,
Cloud Scheduler Admin, Storage Admin, Project IAM Admin.

**Service agents** (Google-managed, created when the APIs are enabled): Cloud Run (reads the image), Cloud Scheduler
(mints the trigger identity's token), Cloud Build, Artifact Registry.

**Bindings whose compatibility with the organization policies is unverified:** (a) roles granted to the project's own
service accounts under the legacy domain restriction (steps 3 and 5); (b) the automatic role grants to the
Google-managed service agents, which are outside the Workspace customer; (c) whether the Free Trial account may use
these four services. No `allUsers` or `allAuthenticatedUsers` binding exists anywhere in this design.

## 8. Hosted verification still required

1. The container builds; image size; cold start, memory and timing at 1 vCPU / 2 GiB; billed seconds of an empty poll.
2. A real metadata-server token: issuer, audience, numeric subject, e-mail and verified flag as the verifier expects.
3. The Supabase gateway passes a non-Supabase bearer token to a function with `verify_jwt = false`.
4. The real signed download link has the form the worker accepts and expires after 120 s.
5. Cloud Scheduler reaches the private service; an unauthenticated call and another identity are refused by Cloud Run.
6. The three bindings in section 7 are accepted without a policy change.
7. Real freshclam update from Cloud Run; behaviour when the update source refuses.
8. The 150 s function limit; end-to-end with fictional PDFs; then the scanner acceptance items already recorded.
