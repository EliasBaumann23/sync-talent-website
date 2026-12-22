# Project Atlas — infrastructure cost register

Last updated 21 Dec 2026. Annual ceiling set by Elias: MXN 200,000 (a maximum, not a target). List prices are the providers' published prices as read on 17 Dec 2026, before taxes and currency conversion. Nothing in sections 3 to 5 is approved or active. Migration A revision 4 was executed on 17 Dec 2026 at an actual additional cost of USD 0 (authorized: USD 0); the project remains on Supabase Free. Every paid service, upgrade or billing activation needs Elias's explicit approval.

## 1. Existing costs

| Item | Purpose | Cost |
| --- | --- | --- |
| Netlify | Website hosting (unchanged) | Plan and amount not known to me; to be filled in by Elias |
| Domain `sync-talent.io` and DNS (GoDaddy) | Web address | Not known to me |
| Google Workspace | Company mailboxes | Not known to me |
| Lovable | Building and maintaining the site | Not known to me |
| Supabase, Free plan | Careers data and sign-in | USD 0 |

## 2. Approved additional costs

None.

## 3. Proposed but unapproved costs

| Item | Monthly | Annual | When | Status |
| --- | --- | --- | --- | --- |
| Supabase Pro | from USD 25 | from USD 300 | Before production launch, not during development | Provisional; needs confirmation of operational and backup requirements, then explicit approval |

Supabase Pro, in the nine points required for any paid recommendation:
1. Problem: on the Free plan the project pauses after about a week without activity, which would stop the public vacancy list and applications; Free has no daily database backups and 1 GB of file storage.
2. Why existing infrastructure is not enough: these are limits of the Free plan itself.
3. Alternatives: stay on Free with a scheduled keep-alive request and our own encrypted exports to Cloudflare R2.
4. Trade-offs: staying on Free costs nothing but leaves recovery entirely to our own export process and depends on a workaround against pausing; Pro gives daily database backups kept 7 days (files are not included in either case, hence the R2 copy).
5. Cost: from USD 25 a month, USD 300 a year, plus usage beyond the included amounts (not expected at this scale).
6. One-time cost: none.
7. Maintenance: none added.
8. Benefit: no pausing; provider-run daily database recovery point.
9. Justified when: real candidate data is about to be collected. To be re-examined at step 8 of the sequence, when the backup configuration is tested; the decision is yours.

## 4. Estimated usage-based costs (none active)

| Item | Free allowance | Expected at current scale | Control proposed |
| --- | --- | --- | --- |
| Private ClamAV on Google Cloud, on demand | Published monthly free allowance for on-demand containers | USD 0 expected; **unverified**. Costs at 100, 500 and 1,000 CVs a month, memory, start-up and scan times will be demonstrated before anything is provisioned | Instance and request ceilings, a budget alert, our own daily scan ceiling; to be confirmed in the scanner phase. Account setup deferred |
| Resend | 3,000 emails a month, 100 a day | USD 0 | Stay on Free; the free plan refuses rather than bills above its limit (to be confirmed at setup) |
| Cloudflare R2 (CV backup copies) | 10 GB stored, 1 million write and 10 million read operations a month | USD 0; a payment method is required on the account | 35-day retention keeps storage small; usage alert to be set at setup |
| Cloudflare Turnstile | Free | USD 0 | None needed |
| Supabase Edge Functions and scheduled runs | Included in the plan | USD 0 | Request limiting and attempt ceilings already in the design |

## 5. Optional future investments (not proposed now)

| Item | Cost | Would become justified when |
| --- | --- | --- |
| attachmentAV (commercial scanner) | EUR 49 a month | Another file format is accepted, a client or counsel requires a commercial scanner, or ClamAV proves inadequate |
| Resend paid plan | USD 20 a month | More than 3,000 emails a month or 100 a day |
| Threatless Starter | USD 15 a month | Not recommended today (operator not identified in its own legal notice) |

## 6. Summary

Additional recurring cost in production as currently estimated: about USD 25 a month (USD 300 a year), all of it Supabase Pro, unapproved and subject to verification. During development: USD 0.

## Stage 4.1 (17–18 Dec 2026)

Actual additional expenditure: **USD 0**. Nothing provisioned, subscribed or activated. Cloudflare's public Turnstile test keys were called three times from the sandbox (no account, no cost).

Proposed future expenditure, each needing Elias's explicit approval (details and the nine points: `docs/careers/scanner-feasibility.md`):

| Item | Expected | Ceiling | Status |
| --- | --- | --- | --- |
| Google Cloud Run inspection service, on demand, `us-east4` | USD 0 per month within the free allowance at 100, 500 and 1,000 CVs per month | About USD 2 per month without the allowance at 1,000 CVs; approximate compute-only exposure of about USD 76 per month with maximum instances 1 (a scenario, not an account-wide ceiling) | Not approved; needs a billing account |
| Cloudflare Turnstile | USD 0 (free plan) | — | Not created |
| Supabase Pro before launch (already recorded) | From USD 25 per month | — | Not approved |

## Stage 4.2B revision 3 (21 Dec 2026)

Actual additional expenditure: **USD 0**. Nothing provisioned, enabled or activated.

Revised estimate for the keyless pull design (details and assumptions: `docs/careers/scanner-revision-3.md`, section 6). Planning envelope proposed by Elias: USD 5 per month (not an authorization, not a technical cap).

| CVs per month | Expected | Without the free allowance, empty poll 15 s | Worst case modelled (empty poll 30 s) |
| --- | --- | --- | --- |
| 0 | USD 0 | USD 1.25 | USD 2.51 |
| 100 | USD 0 | USD 1.46 | USD 2.71 |
| 500 | USD 0 | USD 2.30 | USD 3.55 |
| 1,000 | USD 0 | USD 3.34 | USD 4.59 |

New compared with 17 Dec: polling every 15 minutes is a fixed load whether or not CVs arrive; its hosted cost per poll is not measured. No authentication cost. Not approved; needs the Google Cloud setup authorization.

## Stage 4.2B hosted deployment and qualification (21 Dec 2026)

Authorized by Elias: the Google Cloud resources of the scanner on the existing Free Trial billing account, no upgrade
to paid billing. Planning envelope USD 5 a month (not a technical cap). Budget alert: account-wide, MXN 100 a month,
alerts at 20, 60 and 100 % of actual cost.

| Item | Status | Cost |
| --- | --- | --- |
| Cloud Run service, private, scale to zero | Deployed; Scheduler paused, so nothing runs | Usage-based; **actual amount not read** (billing report lags; console only) |
| Cloud Scheduler, 1 job (paused) | Deployed | Within 3 free jobs per billing account by list price |
| Artifact Registry image, build source bucket, one Cloud Build run | Deployed | Small by list price; actual amount not read |
| Supabase, three Edge Functions | Deployed on Free | USD 0 |
| Cloudflare Turnstile | Free plan | USD 0 |

Updated estimate once the Scheduler runs (details: `docs/careers/scanner-revision-3.md`, section 10):

| CVs a month | Measured request time only (no cold start billed) | Planning case (15 s per poll, in force) | Expected charge |
| --- | --- | --- | --- |
| 0 | USD 0.05 | USD 1.25 | USD 0 if the free allowance applies as published |
| 100 | USD 0.26 | USD 1.46 | as above |
| 500 | USD 1.09 | USD 2.30 | as above |
| 1,000 | USD 2.14 | USD 3.34 | as above |

Columns two and three are the amounts without the free allowance. Measured: warm request time of an empty poll (0.25
to 0.55 s) and the engine start (15.3 s). Not measured: cold start of the container and whether it is billed per poll.
Not verified: actual billed consumption, and what happens to the service when the Free Trial ends. Continuing after
the trial would mean a paid billing account, which needs Elias's approval with the nine-point justification.

## Package 5 (21 Dec 2026)

Built and tested locally: USD 0, nothing provisioned. The code can use two services that remain **proposed and unapproved**: Resend (email; free tier 3,000 emails a month by list, not verified for this account) and Cloudflare R2 (backup; 10 GB free by list, payment method required). Without them email stays queued and backup reports "not configured"; neither blocks applications. Scheduling adds no Cloud Scheduler job (the existing one triggers maintenance).

## Package 5 finalization (21 Dec 2026)

USD 0; nothing provisioned or activated. Facts re-read today from the providers (details and sources: `docs/careers/email-and-backup-accounts.md`):

| Service | Status | Free allowance | First paid step | Expected at 100 / 500 / 1,000 applications a month |
| --- | --- | --- | --- | --- |
| Resend | proposed, unapproved | 3,000 emails a month, 100 a day, 3 domains | Pro USD 20 a month (50,000 emails) | USD 0 (200 / 1,000 / 2,000 emails) |
| Cloudflare R2 | proposed, unapproved | 10 GB, 1 million write-type and 10 million read-type operations a month (read 12 Dec) | USD 0.0185 per GB-month from 1 Jan 2027 | USD 0 (about 0.05 / 0.25 / 0.5 GB) |

Not verified: whether Resend Free needs a payment method; R2 needs one (read 12 Dec). The acceptance run adds no Cloud Scheduler job (one temporary job, deleted) and no other resource.

## Package 5 final review (21 Dec 2026)

USD 0 for this cycle; nothing provisioned by Lovable. Elias activated two accounts himself:

| Service | Status | Billing | Expected | Guard |
| --- | --- | --- | --- | --- |
| Resend | account active, domain verified (owner-reported) | free plan: 3,000 emails a month, 100 a day | USD 0 | first paid step USD 20 a month, only by a deliberate plan change |
| Cloudflare R2 | active, usage-based conditions accepted (owner-reported) | 10 GB and 1 million write-type operations a month free (read 12 Dec) | USD 0 (about 0.5 GB at 1,000 applications a month) | USD 5 budget alert (owner-reported) |

The erasure records added in this cycle are a few hundred bytes each and need two write-type operations per erasure; they do not change the estimate. The acceptance run sends about 10 test emails and stores a few small objects. A hosted recovery drill needs a second Supabase project (free plan allows two active projects per organization by list, not verified for this account); no cost is proposed.

## Update 22 Dec 2026: Supabase Pro active (owner-reported)

Supabase Pro was activated by Elias on 22 Dec 2026: USD 25 a month base (about USD 300 a year), Spend Cap on. This supersedes the "not approved" and "Free plan" entries above for Supabase. A Micro compute upgrade was initiated; its completion and any effect on the amount are not confirmed. Enter the actual amount from the first invoice. No other paid service was activated.

## Update 22 Dec 2026, 21:39 UTC: Micro compute confirmed (owner-reported)

Micro compute completed (1 GB, 60 connections, us-east-1). Recurring cost of the Careers module at launch: Supabase Pro USD 25 a month base (about USD 300 a year), Spend Cap on; whether the plan's included compute credit covers Micro in full is to be read from the first invoice. Google Cloud, Cloudflare R2 and Resend: usage-based, expected within free allowances at launch volume, NOT VERIFIED until the first invoices. No other paid service; nothing was activated by Lovable.
