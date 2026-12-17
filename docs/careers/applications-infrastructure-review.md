# Candidate applications — provider reviews and setup instructions

17 Dec 2026. Companion to `candidate-applications-proposal.md` (revision 3). **Nothing here has been subscribed to, configured or activated.** Facts are taken from each provider's own published pages, read today and linked; I have not tested any of these services, because that needs accounts only Elias can open. This is a technical review, not legal advice.

## A. attachmentAV — technical and data-processing review (deferred)

Status after Elias's decision of 17 Dec 2026 (third round): **not activated, no trial, no subscription.** The launch proposal uses PDF-only intake with strict inspection instead (proposal section 4; alternatives in A2 below). This review is kept for a later integration.

Provider: widdix GmbH, Lichtenwald, Germany. Engine: Sophos.

| Your question | Finding | Source |
| --- | --- | --- |
| Works with Supabase Edge Functions | Yes in principle: one HTTPS request with an access-key header returns the verdict (`clean`, `infected` or `no`) in the same response. No library needed. Not yet tested live | [API definition](https://attachmentav.com/help/virus-malware-scan-api/developer/definition.html) |
| Data-processing agreement | Yes. It is part of the customer terms and takes effect when the order is placed; no separate signature. It incorporates the EU standard processor clauses (Commission Decision 2021/915). Version 1.0, effective 12 Nov 2026. German law. Breach notice within 48 hours | [DPA](https://attachmentav.com/dpa/), [Terms](https://attachmentav.com/terms/) |
| Where files are processed | In the region you choose, one per subscription: Europe (Ireland, default), United States, Canada, India or Australia. File contents stay in that region. A hash of the file, not its content, may be checked against Sophos servers in the US, Ireland, Germany, India, Japan or Australia; the provider cannot pin that lookup to one region | [Security](https://attachmentav.com/help/virus-malware-scan-api/security.html) |
| Retention and deletion of documents | The file is deleted immediately after the scan, whether or not the scan succeeded. In the mode we would use (immediate answer) no scan record is kept. Connection logs with network address, path and status are kept 90 days; the address logged is Supabase's, not the candidate's | [FAQ](https://attachmentav.com/help/virus-malware-scan-api/faq.html), [Security](https://attachmentav.com/help/virus-malware-scan-api/security.html) |
| Confidentiality | File content is never shared with Sophos or any third party; no staff access to file content; encrypted in transit and on the temporary volume; files with sensitive personal data are permitted; ISO 27001 certified. Sub-processors: Amazon Web Services (hosting, in the chosen region), Sophos (hash lookup only), Google Workspace (support email only) | [FAQ](https://attachmentav.com/help/virus-malware-scan-api/faq.html), [DPA](https://attachmentav.com/dpa/) |
| File sizes | 10 MB when the file is sent directly, 200 MB when the scanner fetches it from a link; our limit is 10 MB either way. Each request times out after 60 seconds | [API definition](https://attachmentav.com/help/virus-malware-scan-api/developer/definition.html) |
| Volumes | Medium plan: 50,000 scans a month, 2 requests a second, 5 at once | [Throttling and quotas](https://attachmentav.com/help/virus-malware-scan-api/developer/throttling-and-quotas.html) |
| Price and extra charges | EUR 49/month or EUR 539/year; 14-day free trial. No overage billing: above the monthly quota, scans are refused until the next month or an upgrade. Billed through FastSpring | [Pricing](https://attachmentav.com/pricing/virus-malware-scan-api/), [Setup guide](https://attachmentav.com/help/virus-malware-scan-api/setup-guide/) |
| Failures and retries | Too many requests or quota exhausted: refused with a "retry after" hint. Timeout and provider errors are distinct answers; the provider recommends retrying with growing delays. It does not retry for us in this mode | [API definition](https://attachmentav.com/help/virus-malware-scan-api/developer/definition.html), [Throttling and quotas](https://attachmentav.com/help/virus-malware-scan-api/developer/throttling-and-quotas.html) |

How we would use it:
- Mode: immediate answer. `careers-scan` creates a link to the quarantined file valid for about two minutes and asks attachmentAV to fetch and scan it. The file never passes through the function's memory. Alternative with the same result: send the file bytes directly (10 MB limit, equal to ours). To be decided in the trial by measuring both.
- Only the exact answer `clean` releases a file. `infected` deletes it. Everything else (`no`, timeout, refusal, any error) leaves it in quarantine and schedules a retry as described in proposal section 4.
- Nothing identifying the candidate is sent: the link contains two random identifiers.
- Quota watch: the daily process reads the remaining quota (a free call) and warns Admin below 10 %.

Open points for you and counsel:
1. Region. Europe is the default and involves no transfer under the provider's own agreement; the United States or Canada are closer to Mexico. Which is appropriate for candidates in Mexico under Mexican data-protection law is a legal question I cannot answer.
2. The agreement is the provider's standard text; it is accepted by ordering, not negotiated.
3. The terms are offered to businesses only; the subscribing entity should be the company.
4. Live verification still to do in the trial: verdicts for a clean PDF, the harmless standard test file, an oversized file, an expired link, and behaviour at the rate limit.

## A2. Lower-cost private scanning alternatives (read 17 Dec 2026; none tested, none activated)

### Threatless (hosted)

| Point | Finding | Source |
| --- | --- | --- |
| Engine | ClamAV, file streamed in memory | [Privacy docs](https://trythreatless.com/docs/core-features/privacy) |
| Price | Free: 5 scans per clock hour. Starter USD 15/month: 50 an hour. Limits are hourly, not monthly; above the limit requests are refused until the next hour | [Pricing](https://trythreatless.com/pricing) |
| File size | 10 MB, equal to our limit | [Pricing](https://trythreatless.com/pricing) |
| Retention | File contents not stored after the verdict. Kept on the account: filename, verdict, size, duration, time. We would send a random name | [Privacy policy](https://trythreatless.com/privacy) |
| Data-processing addendum | Published; acts as processor for file contents; sub-processor list only on request | [DPA](https://trythreatless.com/dpa) |
| Operator | The legal notice and privacy policy state that the operating company's registration details are still to be completed | [Legal notice](https://trythreatless.com/legal) |
| Hosting location | Not stated ("may be hosted or accessed from more than one country") | [Privacy policy](https://trythreatless.com/privacy) |
| What "clean" means | No known ClamAV signature matched; expressly not a warranty | [Terms](https://trythreatless.com/terms) |
| Self-hosting | Docker images provided; then signatures, database and compliance are ours | [Terms](https://trythreatless.com/terms) |

View: the free plan covers the volume, but candidate CVs are personal data and the contracting party cannot currently be identified from its own published notice. Not recommended for real candidate data until that is resolved. Usable for development with fictional files.

### ClamAV run privately (chosen as second layer, 17 Dec 2026; not created)

- Open source, no licence fee. The project's documentation recommends at least 3 GiB of memory (4 GiB preferred), because loading the signatures alone takes more than 1.2 GiB ([ClamAV documentation](https://docs.clamav.net/manual/Installing/Docker.html)). It therefore cannot run inside a Supabase Edge Function (256 MB).
- On demand (for example Google Cloud Run, started per scan and stopped afterwards): the published free allowance is 180,000 processor-seconds, 360,000 GiB-seconds of memory and 2 million requests a month ([Cloud Run pricing](https://cloud.google.com/run/pricing)). A scan that takes about a minute at 4 GiB uses about 240 GiB-seconds, so a few hundred scans a year stay far inside it. Expected fee USD 0; a billing account is required. Not tested. Needs: a Google Cloud account, a container image rebuilt periodically, a shared secret between `careers-scan` and the scanner, and a region choice. CVs do not leave your own accounts.
- Always-on small server: roughly USD 5 to 15 a month for 4 GB of memory, plus patching and monitoring. Not proportionate for two users.
- Limitation in every form: signature-based; generally regarded as weaker on malicious documents than commercial engines (my assessment, not measured here).

### Guidance used

OWASP's file-upload guidance asks for an allowlist of types, size limits, storage away from the site, scanning with antivirus or a sandbox "if available", and removal of active PDF content (JavaScript, launch actions, embedded files) before others open the file ([OWASP File Upload Cheat Sheet](https://cheatsheetseries.owasp.org/cheatsheets/File_Upload_Cheat_Sheet.html)). The launch proposal meets the last point by refusing such files rather than rewriting them.

## B. Cloudflare R2 — independent CV backup

### Design

```text
Supabase (primary)                                   Cloudflare R2 (private bucket, no public access)
careers-cv  ── daily: new clean CVs ── encrypt ───▶  cv/<document id>.enc          kept while the CV exists
careers_* tables ── daily manifest ── encrypt ────▶  manifest/<date>.json.enc      deleted after 35 days
            (optional) daily table export ────────▶  db/<date>.enc                 deleted after 35 days
erasure ── same day ── delete copy ───────────────▶  cv/<document id>.enc removed
erasure ledger entry (identifiers only) ──────────▶  erasure-ledger/<id>.json      kept
weekly: download, decrypt, compare SHA-256, compare counts ◀── read-only
```

- Encryption happens inside Supabase before upload (AES-256, a fresh random value per file). Cloudflare stores unreadable data and never holds the key. The key is a function secret; you keep one offline copy. Without the key the backup cannot be read by anyone, including us, so the offline copy matters.
- Object names are document identifiers only. No name, email or file name leaves Supabase unencrypted.
- The bucket is private, has no public address, and is reachable only with one access key limited to reading and writing objects in that single bucket. That key cannot create, list or delete buckets or change settings. R2 documents this bucket-limited permission ([R2 authentication](https://developers.cloudflare.com/r2/api/tokens/)).
- 35-day retention is done with R2's own expiry rules on the dated folders ([object lifecycles](https://developers.cloudflare.com/r2/buckets/object-lifecycles/)); R2 states objects are usually removed within 24 hours of their expiry. The rule is set once by you in the dashboard, because the restricted key deliberately cannot change it.
- CV copies are not on a timer: a copy exists while its CV legitimately exists and is deleted on the day of erasure or retention expiry. That is what lets a CV lost or damaged in Supabase be recovered, and what keeps erased people out of the backup.
- No object-locking is used, on purpose: a lock would prevent the same-day deletion that an erasure requires.

### Erasure and recovery

- An erasure deletes the R2 copy in the same procedure and records the document as removed; the weekly check also confirms that no copy exists for any erased document.
- The erasure ledger is written to R2 as well as to the database. A database restored to last Tuesday would otherwise have forgotten Wednesday's erasure; the R2 copy has not.
- Recovery procedure: (1) restore the database into a closed environment; (2) load the ledger from R2 and re-apply every erasure; (3) restore only files whose documents are still live; (4) verify counts and checksums; (5) only then open to staff. Step 2 is a mandatory gate in the written runbook and is tested in every drill.
- Dated items (manifests and the optional table export) can contain data of a person erased afterwards for up to 35 days. They are encrypted, never restored without step 2, and expire on their own. The privacy notice should mention the period.

### Where the data is stored

R2 offers three controls ([data location](https://developers.cloudflare.com/r2/reference/data-location/)):
- Jurisdiction, a guarantee: European Union or United States. Fixed at creation; cannot be changed later.
- Location hint, best effort only: for example western or eastern North America, western Europe.
- Automatic: nearest region to whoever creates the bucket.

Recommendation: choose a jurisdiction rather than a hint, because only a jurisdiction is guaranteed; which of the two is a point for counsel, ideally the same choice as for the scanner. Since the content is encrypted before upload, Cloudflare processes unreadable data in either case.

### Cost

Read today from [R2 pricing](https://developers.cloudflare.com/r2/pricing/): free each month are 10 GB stored, 1 million write-type and 10 million read-type operations; no charge for downloading. Beyond that, storage costs USD 0.015 per GB-month, rising to USD 0.0185 for subscriptions that start on or after 1 January 2027.

| Scenario | Stored | Monthly cost |
| --- | --- | --- |
| First year, a few hundred CVs | under 1 GB | USD 0 |
| 5,000 CVs averaging 1 MB | about 5 GB | USD 0 |
| 5,000 CVs at the 10 MB maximum | about 50 GB | about USD 0.74 |

Operations (a few hundred a day) stay far inside the free allowance. Cloudflare requires R2 to be enabled with a payment method even when the bill is zero.

### What you would set up (after approval, about 15 minutes)

1. Cloudflare account, enable R2.
2. Create one bucket (suggested name `synctalent-careers-cv-backup`), choosing the jurisdiction; leave public access off.
3. Add two expiry rules: folder `manifest/` after 35 days; folder `db/` after 35 days.
4. Create one access key with "Object Read & Write", limited to that bucket.
5. Hand over, through the secure secrets form only, never in chat: account identifier, access key identifier, secret access key, bucket name, jurisdiction.
6. The backup encryption key is generated during setup and shown to you once for your offline copy.

Not yet proven: that encrypting and copying files fits within the limits of a Supabase function at our batch size. The job is designed to work in small batches and continue on the next run; this is measured in the first drill before anything depends on it.

## C. Resend — configuration instructions

### What I found on your domain today (public records, read-only)

- DNS is hosted at GoDaddy.
- Mail for `sync-talent.io` is received by Google.
- The domain publishes a strict anti-spoofing policy (DMARC "reject"). This is good, and it means a mistake in the records below would cause confirmation emails to be rejected rather than merely flagged. The setup must be tested before any candidate depends on it.

### Steps (none performed; each needs your approval)

1. Mailboxes in Google Workspace: create `careers@sync-talent.io` as the shared recruitment mailbox. Create `notifications@sync-talent.io` as an address or alias so that anything sent to it is not lost; candidates' replies go to `careers@` through the reply-to setting.
2. Resend account in the company's name.
3. Add the domain. Because the sender is `notifications@sync-talent.io`, the domain to add is `sync-talent.io` itself; Resend states that verifying only a subdomain does not allow sending from the main domain ([add a domain](https://resend.com/docs/add-a-domain)).
4. Resend then shows the exact DNS records to create: a signing record (DKIM) and return-path records placed under a `send` sub-name. Copy them exactly into GoDaddy. They are additions; the existing records for Google mail and the existing policy are not edited. I will check the records Resend shows against your current ones before you save anything.
5. Wait for "verified" (Resend says usually within 15 minutes; it gives up after 72 hours).
6. Create an access key limited to sending, for that domain only, and a signing secret for delivery-status callbacks. Both go into the secure secrets form, never into chat.
7. Test from the development environment to addresses you control at Google and Microsoft: confirm delivery to the inbox and that the message passes the domain's policy.

Settings, all changeable without code changes:

| Setting | Value |
| --- | --- |
| Sender | `SYNC TALENT Careers <notifications@sync-talent.io>` |
| Reply-to | `careers@sync-talent.io` |
| Team notifications to | `careers@sync-talent.io` |
| Portal link base | the signed-in portal address |

Choice to confirm: Resend recommends sending from a subdomain (for example `notifications@careers.sync-talent.io`) to keep automated mail's reputation separate from your normal company mail ([domains](https://resend.com/docs/dashboard/domains)). Your specified address on the main domain works too. With only two short transactional emails per application the risk is small; I will follow your specified address unless you prefer the subdomain.

### Data-processing points for counsel

- Resend lets you choose the sending region (North Virginia, Ireland, São Paulo, Tokyo), but states that all account data, including email records and logs, is stored in the United States whatever region is chosen ([regions](https://resend.com/docs/dashboard/domains/regions)).
- Resend keeps email data for 30 days on its standard plans (its pricing and callback documentation, read today). Its duplicate protection for retries lasts 24 hours ([idempotency keys](https://resend.com/docs/dashboard/emails/idempotency-keys)).
- From the earlier review: a data-processing addendum applies automatically to every account; Resend states it does not sign country-specific agreements.
- What Resend would receive: the candidate's name and email address and the confirmation text; for the team notification only `careers@`, the reference and the position title.
- Not verified: whether an individual email record can be deleted from Resend before the 30 days on request.

## D. Summary of costs

| Service | Monthly |
| --- | --- |
| Supabase Pro (from launch) | from USD 25 |
| Malware protection at launch (strict PDF inspection plus private ClamAV) | USD 0 expected |
| attachmentAV Medium (deferred, only if added later) | EUR 49 |
| Resend | USD 0 up to 3,000 emails |
| Cloudflare R2 | USD 0 expected |
| Cloudflare Turnstile | USD 0 |
| Total at launch | about USD 25 |
