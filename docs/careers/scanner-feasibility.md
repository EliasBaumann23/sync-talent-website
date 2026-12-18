# Private document inspection service — feasibility and cost (Stage 4.1)

Assessment only, 17–18 Dec 2026. Nothing was provisioned, no account opened, no billing activated, no candidate file used.
**Measured** = run in the development sandbox with fictional PDFs (`tests/careers/scanner/`). **Documented** = from the provider's published pages, read on the date given. **Estimate** = neither.

## 1. Recommended architecture

One private container on Google Cloud Run doing both checks and returning two independent results:

1. Strict PDF inspection with qpdf, through the pikepdf library (no rendering, no execution).
2. Malware scan by a local ClamAV daemon in the same container.

The Supabase function sends the PDF bytes with its checksum, a request id and the document id — no name, email or file name. The answer repeats those three values; the function rejects anything that does not match, and the database stores each result only with the checksum of the stored file (Migration C). The service cannot release anything.

Settings: 1 vCPU, 2 GiB, request timeout 60 s, concurrency 2, **maximum instances 1**, scale to zero, "require authentication" (Google-signed identity token of one dedicated service account, checked by Cloud Run before the container sees the request), no public access, non-root user, read-only code, in-memory temporary files deleted after each request, logs contain ids and result codes only.

## 2. Strict PDF inspection

| | |
| --- | --- |
| Library | qpdf 12.4.2 (Apache-2.0) through pikepdf 10.18.4 (MPL-2.0); both installed fresh from the public registries on 17 Dec 2026. No paid dependency |
| Why | A real parser: reads compressed object streams and indirect references, repairs nothing silently (its syntax check is part of the verdict). Alternatives considered: pypdf (BSD, pure Python, more lenient), pdfcpu (Apache-2.0, Go, good but a second language), MuPDF (AGPL, avoided), keyword tools such as pdfid (not sufficient: a script inside a compressed stream is invisible to them) |
| Rejected content (prototype, measured) | JavaScript, automatic and launch actions, embedded files, rich media, XFA and interactive forms, encryption or password, remote/submit/import actions, malformed or truncated structure, more than 50,000 objects or 200 pages, a stream decoding to more than 64 MB or 256 MB in total |

Measured on fictional samples (each in its own process):

| Sample | Verdict | Time | Peak memory |
| --- | --- | --- | --- |
| Simple CV; CV saved with compressed object streams; 300 KB CV; 10.3 MB CV | passed | 0.000–0.14 s | 31–67 MB |
| JavaScript as open action; JavaScript hidden in a compressed object stream | rejected | 0.001 s | 32 MB |
| Launch action; embedded file; rich media; XFA form; encrypted; truncated; not a PDF | rejected | ≤ 0.004 s | 32 MB |
| Decompression bomb (80 KB on disk, 80 MB decoded) | rejected | 0.36–1.2 s | 191 MB |

Limitations: image data in JPEG, JPEG 2000, fax or JBIG2 encoding is accepted without being decoded (normal for scanned CVs); fonts are not analysed; all interactive forms and all encrypted PDFs are refused, including harmless ones — the candidate is asked for a normal PDF; the prototype is 90 lines and not the production service. **Required before launch:** a corpus of about 50 ordinary CVs exported from Word, Google Docs, LibreOffice, macOS, Canva, LinkedIn and scanners to measure false rejections, plus public malicious-PDF test files for misses.

## 3. ClamAV

Measured (ClamAV 1.5.5, signatures of 17 Dec 2026: daily 28214, main 63, bytecode 339; sandbox with 8 fast vCPUs):

| | |
| --- | --- |
| Signature files | 108 MB on disk; full download 17 s |
| Daemon ready (signatures loaded) | 16.2 s |
| Memory after loading / peak during scans | 972 MB / 1,132 MB |
| Scan through the daemon | 0.09–0.15 s for small files, 0.63 s for 10.3 MB |
| One-shot scanner (loads signatures per file) | 8.3 s, 997 MB peak |
| Standard antivirus test file | detected. **The same test string attached inside a PDF was not flagged by ClamAV**, and was rejected by the PDF inspection as an embedded file — the two checks are not interchangeable |

Documented: the ClamAV project recommends 3 GiB minimum, 4 GiB preferred, because the default reload keeps two copies of the signatures in memory for a short time ([ClamAV Docker documentation](https://docs.clamav.net/manual/Installing/Docker.html)). In an on-demand container signatures are loaded once at start and never reloaded, and load-testing of downloaded files is switched off, so 2 GiB is sufficient by measurement; 3 GiB is the fallback if Cloud Run shows otherwise.

Signature freshness with scale to zero: the image is rebuilt weekly with current signatures; at every start the updater fetches the small daily differences before the daemon starts; the service reports the signature age with every answer and the backend treats "clean" from signatures older than 48 hours as a failure (implemented in `scanner.ts`). If updates fail, CVs stay in quarantine and are flagged; nothing is released.

Estimates, not measured: cold start on one Cloud Run vCPU 30–60 s (signature load is mostly single-threaded; startup CPU boost is free); image size 0.6–0.9 GB. A first request that meets a cold start may exceed the 60 s call timeout and is then retried by the queue (back-off 15 min, at most 5 attempts). **To measure in Stage 4.2 before any decision is final.**

## 4. Cost model

Prices: Cloud Run request-based billing, Tier 1 region, USD 0.000024 per vCPU-second, USD 0.0000025 per GiB-second, USD 0.40 per million requests; free each month per billing account: 180,000 vCPU-seconds, 360,000 GiB-seconds, 2 million requests ([Cloud Run pricing](https://cloud.google.com/run/pricing); figures cross-read on 17 Dec 2026 from [this regional table](https://vmprices.com/serverless/cloud-run/) and [Google's Firebase cost page](https://firebase.google.com/docs/app-hosting/costs)). Artifact Registry: 0.5 GB free, then USD 0.10 per GB-month ([pricing](https://cloud.google.com/artifact-registry/pricing)). Cloud Build: 2,500 free build-minutes per month ([pricing](https://cloud.google.com/build/pricing)).

Assumptions (deliberately pessimistic): every scan meets a cold start; 60 billed seconds per scan (start, update, transfer, both checks) at 1 vCPU and 2 GiB, for an average 1 MB file and for a 10 MB file alike (the scan itself differs by under a second); 20 % extra for retries and failed scans.

### A. On-demand private Cloud Run service (recommended)

| CVs per month | vCPU-seconds | GiB-seconds | Share of free allowance | Cost without free allowance | Expected cost | Per year |
| --- | --- | --- | --- | --- | --- | --- |
| 100 | 7,200 | 14,400 | 4 % | USD 0.21 | USD 0 | USD 0 (≤ 2.50) |
| 500 | 36,000 | 72,000 | 20 % | USD 1.04 | USD 0 | USD 0 (≤ 12.50) |
| 1,000 | 72,000 | 144,000 | 40 % | USD 2.09 | USD 0 | USD 0 (≤ 25) |

Other items: image storage USD 0–0.04 per month (estimate, depends on image size); weekly rebuild about 20 of 2,500 free build-minutes; requests, logs (50 GiB free per project) and inbound transfer: USD 0; no persistent storage; no minimum instance. Regional difference: Tier 2 regions cost 40 % more per second and have a smaller allowance; `us-east4` and `europe-west1` are both Tier 1.

Uncertainty: the free allowance is per billing account and Google may change it; cold-start time is an estimate; a billing account with a payment card is required even at USD 0.

### B. Always-on private scanner

Cloud Run with one instance kept warm (1 vCPU, 2 GiB, idle rate USD 0.0000025 per vCPU-second and per GiB-second): about **USD 19.70 per month, USD 237 per year**, at any of the three volumes. A small virtual machine with 2 GB is in the same range (about USD 12–13 per month, not re-verified today); the free-tier machine (1 GB) cannot hold the signatures (measured 1.0–1.1 GB). Benefit: no cold start. Not justified at 100–1,000 CVs per month.

### C. Managed scanning service (benchmark)

attachmentAV: EUR 49 per month, EUR 588 per year (reviewed 17 Dec 2026, deferred). Threatless: free at 5 scans per hour, USD 15 per month at 50 per hour, legal entity not stated (same review). Both replace only the malware scan, send CVs to a third party, and still need the PDF inspection.

### Spending controls

Enforceable: maximum instances 1 (about USD 76 per month at list price if that single instance were busy every second of the month. This is an approximate compute-only exposure scenario, not a hard account-wide financial ceiling: network, storage, logging and any other service on the same Google Cloud account are outside it, and a budget alert notifies but does not stop spending), authentication required (unauthenticated requests never start a container), request timeout, and upstream the application limits: unfinished uploads capped at 100, starts capped at 200 per hour, at most 5 scan attempts per document. Not enforceable: a Google budget alert only sends an email; it should still be set at USD 5.

Supabase side: every inspection reads the CV from storage and sends it to the scanner. At 1,000 CVs of 1 MB that is 1–2 GB a month against 5 GB of included transfer on Free; at 1,000 CVs of 10 MB it is 10–20 GB and exceeds Free ([Supabase pricing](https://supabase.com/pricing), read 18 Dec 2026). Whether transfer between Storage and a function counts is not verified. Pro (250 GB) is already the recommendation before launch.

### The nine points for option A

1. Problem: a CV must not reach a recruiter's computer before two independent checks. 2. Existing infrastructure: a Supabase function has 256 MB and 2 s of processor time; ClamAV needs about 1 GB and 16 s to load. 3. Cheaper alternatives: PDF inspection alone (USD 0, rejected by decision of 17 Dec); Threatless free tier (third party, entity unknown). 4. Trade-offs: cold starts delay release by up to a minute or a retry cycle; a second provider to maintain. 5. Recurring: expected USD 0 per month and year, at most about USD 2 per month without the allowance. 6. One-time: USD 0; about half a day of setup work. 7. Maintenance: automated weekly rebuild; monthly look at failures and signature age (15 min); ClamAV and base-image updates a few times a year (1–2 h per quarter in total). 8. Benefit: no file with a known signature or active PDF content is released; measured by counts of passed, rejected, infected, failed. 9. Trigger: approve when Stage 4.2 is authorized; move to option B only if cold starts make more than 1 in 10 releases wait longer than 15 minutes.

## 5. Region and privacy

The Supabase project is in AWS `us-east-1` (N. Virginia). Cloud Run `us-east4` (N. Virginia, Tier 1) keeps the transfer short and within the same country; `europe-west1` (Belgium, Tier 1) is possible at the same price but each CV would cross the Atlantic for the check while its stored copy stays in the United States, so an EU scanner does not make the data EU-resident. Recommendation: `us-east4`, subject to counsel.

For legal review before production: Google Cloud data-processing terms and the transfer from Mexico to the United States (already the case for Supabase); that request metadata and logs are kept by Google under its own retention (the service itself logs ids only and stores no file); that the signature updater contacts ClamAV's distribution network (Cisco Talos) with the container's address but sends no file; mention of the processor and the automated security check in the Privacy Notice.

## 6. Decision needed from Elias (nothing is provisioned until then)

A Google Cloud account with billing for CAIRE BAUMANN TI MX, the region (`us-east4` proposed), and authorization to build and measure the container in Stage 4.2 with fictional PDFs. Expected cost USD 0 per month.

## Decisions by Elias, 18 Dec 2026 (Stage 4.1 review)

Accepted provisionally: the combined private PDF inspection and ClamAV service on Cloud Run; preferred region `us-east4` (Northern Virginia), subject to the final privacy review; initial configuration 1 vCPU, 2 GiB memory, minimum instances 0, maximum instances 1, concurrency 1; 3 GiB only if measured memory use justifies it. Kept as Stage 4.2 requirements: signature freshness, parser resource limits, scan-limit error handling, private service authentication, synthetic PDF compatibility testing and a measured cold start. Nothing is provisioned and no billing is authorized.
