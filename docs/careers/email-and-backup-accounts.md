# Resend and Cloudflare R2: free-tier operation, facts checked 21 Dec 2026

Nothing is signed up, activated or changed. Both remain **proposed and unapproved**. Sources are the providers' own pages, read today.

**Update 21 Dec 2026, evening:** Elias reports both accounts created and configured (details in `deployment-register.md`). Not verified from here. The R2 lifecycle rules must stay limited to `db/` and `inventory/`: `cv/` and `erasure/` must never expire by rule. Acceptance emails to candidates go to Resend's test address `delivered+...@resend.dev`; Resend refuses invented domains.

## 1. Resend (email)

| Point | Finding | Source |
| --- | --- | --- |
| Free plan | USD 0; 3,000 emails a month and 100 a day (UTC day); sent and received both count; each recipient counts | resend.com/pricing, resend.com/docs/knowledge-base/account-quotas-and-limits |
| Over the limit | the request is refused (429), not queued by Resend, no overage on Free | same |
| Domains on Free | 3 (an older Resend blog post says 1; the current pricing and quota pages say 3) | same |
| Next plan | Pro USD 20 a month for 50,000 emails | resend.com/docs/knowledge-base/what-is-resend-pricing |
| Payment method for Free | NOT VERIFIED | to confirm at sign-up |
| Where data is stored | account data, email metadata and logs are stored in the United States whatever sending region is chosen | resend.com/docs/dashboard/domains/regions |
| Sending regions | N. Virginia, Ireland, São Paulo, Tokyo; a 2023 Resend post says region choice needs a paid plan: NOT VERIFIED for today | same; resend.com/blog/new-free-tier |
| Data processing agreement | pre-signed, in force for every account; Resend does not sign country-specific agreements | resend.com/security/gdpr |
| Subprocessors | all listed in the United States (AWS for hosting and sending, among others) | resend.com/legal/subprocessors |
| How long Resend keeps email content and logs | NOT VERIFIED today (recorded on 12 Dec as 30 days from its documentation) | to confirm before the Privacy Notice is final |

Expected consumption: two emails per application (confirmation, team notification).

| Applications a month | Emails | Within Free |
| --- | --- | --- |
| 100 | 200 | yes |
| 500 | 1,000 | yes |
| 1,000 | 2,000 | yes |
| more than 50 on one day | over 100 that day | the rest waits: our queue retries with growing pauses for three days, the application itself is unaffected |

What the emails contain: the candidate's confirmation goes to the candidate's address with the vacancy title and the
reference; the team notification holds the reference and a link to the portal, no candidate details, no attachment.
Consequence for the Privacy Notice: a recipient in the United States (Resend) processes the candidate's email address.

## 2. Cloudflare R2 (backup)

| Point | Finding | Source |
| --- | --- | --- |
| Storage price | USD 0.0185 per GB-month for subscriptions starting on or after 1 Jan 2027 (USD 0.015 before, until 15 Mar 2027) | developers.cloudflare.com/r2/pricing |
| Operations | USD 4.50 per million write-type, USD 0.36 per million read-type; no charge for downloading data | same |
| Free allowance each month | 10 GB stored, 1 million write-type, 10 million read-type operations (read on 12 Dec; not re-read in full today) | same |
| Payment method | required to enable R2 even when the bill is zero (read on 12 Dec) | to confirm at sign-up |
| Location | default: nearest region to the creator; a location hint is best effort; a **jurisdiction** (EU, US) guarantees storage and processing there | developers.cloudflare.com/r2/reference/data-location |

Expected consumption at 1,000 CVs of 0.5 MB plus 35 daily exports: about 0.5 GB and a few hundred operations a day:
USD 0. Even 50 GB would cost under USD 1 a month. Our code encrypts before upload, so R2 holds unreadable data only.

## 3. Owner checklist (only after you approve each service)

Resend
1. Create the account with a company address. Stop if a payment method is demanded for Free and tell me.
2. Add the sending domain (suggested `mail.sync-talent.io`). Resend shows DNS records (SPF, DKIM; DMARC is recommended). These are DNS changes: not authorized yet.
3. Create one API key limited to "sending" for that domain.
4. Enter, in your own terminal: `CAREERS_RESEND_API_KEY`, `CAREERS_EMAIL_FROM` (for example `SYNC TALENT Careers <careers@mail.sync-talent.io>`), `CAREERS_TEAM_EMAIL`, `CAREERS_SITE_URL=https://sync-talent.io`, optional `CAREERS_EMAIL_REPLY_TO`.
5. Download the pre-signed data processing agreement and have the terms reviewed.

Cloudflare R2
1. Enable R2 (payment method expected; USD 0 at our volume).
2. Create one private bucket, suggested `synctalent-careers-backup`, and choose the jurisdiction at creation (it cannot be changed later). Leave public access off.
3. Add two expiry rules: prefix `db/` after 36 days, prefix `inventory/` after 36 days (one day more than our own 35).
4. Create one API token limited to "Object Read & Write" on that bucket only.
5. Generate the backup key once: PowerShell `[Convert]::ToBase64String((1..32 | ForEach-Object { Get-Random -Maximum 256 }))` is NOT suitable (not a cryptographic generator); use `openssl rand -base64 32` in Cloud Shell. Keep one offline copy.
6. Enter: `CAREERS_R2_ENDPOINT` (for the EU jurisdiction `https://<account id>.eu.r2.cloudflarestorage.com`), `CAREERS_R2_BUCKET`, `CAREERS_R2_ACCESS_KEY_ID`, `CAREERS_R2_SECRET_ACCESS_KEY`, `CAREERS_BACKUP_KEY`.

Without these settings email stays queued and backup reports "not configured". Neither blocks applications, but
launch with real candidates without a backup contradicts the agreed launch gate.
