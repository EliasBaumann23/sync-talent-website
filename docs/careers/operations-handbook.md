# Careers: operational handbook (version of 22 Dec 2026)

One place for running the Careers module. Detailed procedures stay in the documents named in each section.
Status words: **deployed** (on the hosted project), **prepared** (in the repository, not deployed), **not built**.

## 0. Architecture and service inventory
| Service | Used for | Account detail | Cost |
| --- | --- | --- | --- |
| Netlify | public site and staff portal; auto publishing locked, publication by hand | production `sync-talent.io` | see cost register |
| Supabase (Pro, Spend Cap on) | database, staff sign-in, private CV storage, functions `careers-apply`, `careers-scanner`, `careers-staff`, `careers-housekeeping` | project `whshftshatlasonqjsxe` | USD 25 a month base (O); Micro compute not confirmed |
| Google Cloud | private scanner service and its Scheduler job `careers-scanner-poll` | project `sync-talent-atlas-scanner`, `us-east4` | usage; from invoices |
| Cloudflare | R2 (encrypted export and CV copies, erasure records), Turnstile on the form | R2 US jurisdiction | usage; from invoices |
| Resend | candidate confirmation, team notification, emergency erasure notice | sending-only key | see cost register |
The site never holds the backend key; privileged work runs in the Supabase functions; the scanner holds no Supabase
credential. Staff access is decided by `careers_role()` alone. Provider backups (Pro) are additional, not a replacement
for R2.

## 1. Staff access and two-step sign-in
- Sign-in: `/admin/login`, email and password, then a six-digit code from an authenticator app (`/two-step`). Deployed; enforced by the database and the staff functions since 22 Dec 2026.
- Roles: Admin and Editor, kept in the staff register (`careers_admin_users`), never in the profile. Public sign-up is off.
  A new staff member is created by the project owner in the Supabase dashboard and added to the register by an
  authorized database step; least privilege (Editor unless Admin tasks are needed). Each addition needs Elias's authorization.
- Every staff member registers **two** authenticators on different devices (Account Security). The last one cannot be removed.
- Lost one authenticator: sign in with the other, remove the lost one, add a new one.
- Lost both: the Supabase project owner opens Authentication → Users → the person, removes the authenticator factors,
  the person signs in with the password and registers again at `/two-step`. Record date, person and reason.
  Only while the person is present and identified, and with a password change in the same sitting: for that moment
  the password alone is enough to register an authenticator.
- Forgotten password: "Forgot password?" on the sign-in page; with an authenticator registered the new password also
  needs a code.
- Owner account: the Supabase, Google Cloud, Cloudflare, Resend and Netlify accounts each need their own two-step
  sign-in; they can bypass everything above.

## 2. Vacancy management
- Positions → New Position. Application method: Native (form on the site) or External (approved HTTPS address).
- A vacancy is public only after approval; a named client needs the separate named-client approval. Confidential
  vacancies never show client identity. Publication date and history are permanent.
- Closing a vacancy starts the 12-month retention period of its applications.
- Vacancies whose address starts with `acceptance-test-` are fictional, never public, and stay archived.

## 3. Candidate applications and documents
- Applications → table or board → one application. Editors and Admins: view, notes, non-final stages. Admin only:
  Hired, Rejected, Withdrawn, reopening. Notes are permanent; a correction is a new note.
- A CV is PDF only, up to 10 MB. It is available to staff only after the document inspection and the antivirus scan
  both pass. A rejected or infected CV stays blocked; the application remains. Ask the candidate for a new file by
  email; never ask for it as an attachment to a personal mailbox.
- Every CV download is logged with the person and time. Do not store downloaded CVs outside approved company storage;
  delete local copies after use.
- Matching emails are never merged automatically; only an Admin decides on duplicates.

## 4. Consent and client-transfer authorization
- The form records two consents with notice version, language and time: recruitment (required) and Talent Pool
  (optional, never pre-ticked).
- **Neither is permission to send a candidate's profile to a client.** Before every presentation to a client, send the
  candidate: the client's name, the opportunity, the destination country, the data to be shared, and the purpose.
  Present the profile only after the candidate's written "yes" (email to careers@sync-talent.io).
- The system has no record type for this authorization (not built). Until it has: keep the email, and add a note to
  the application: "Client transfer authorized on DATE for COMPANY, OPPORTUNITY; email kept in the careers mailbox."
  A refusal is recorded the same way. No note, no presentation.
  Accepted as the workflow of the initial release (22 Dec 2026). The emails stay in the careers mailbox for as long
  as the application exists; an authorization covers one company and one opportunity only.

## 5. Retention, withdrawal and erasure
- Automatic, daily: an application is erased 12 months after its vacancy closed; with Talent Pool consent, 24 months
  after the latest consent. Periods are a database setting (currently 12 and 24).
- Talent Pool withdrawal: Admin, on the application ("withdraw future-opportunities consent").
- Rights requests (access, rectification, cancellation, objection) arrive at careers@sync-talent.io. Verify identity,
  answer within 20 days, carry out within the following 15 days. The request register has no screen yet (not built):
  log each request in a note on the application and keep the email.
  Accepted as the workflow of the initial release (22 Dec 2026). Deadline tracking: on the day of receipt put two
  entries in the careers calendar, "answer by" (day 20) and, once granted, "carried out by" (15 days later); the note
  states date received, right requested, identity check, decision, date answered, date carried out. Evidence: the
  request, the identity proof seen (do not store a copy of an identity document), the answer and the note are kept;
  for an erasure the system's erasure record is the proof and the emails are kept without the erased details.
- Erasure: Admin, on the application, with the reason. It removes the files and their backup copies, anonymizes the
  record, and writes an erasure record to the backup store first. Erasure cannot be undone.

## 6. Emergency erasure (backup store unavailable)
- Normal erasure refuses while the backup store cannot take the erasure record.
- Only an Admin may tick "erase although the backup store is unavailable". The system first sends a notice with
  identifiers only to the team mailbox; if the email provider does not accept it, nothing is erased.
- The answer says "not complete" until the store holds the record; the next maintenance run writes it.
- Keep every such notice in the mailbox permanently. A recovery must be given all of them (section 8).
- If both the backup store and email are down, the erasure waits. Do not work around it.

## 7. Scanner
- Private service in Google Cloud project `sync-talent-atlas-scanner`, region `us-east4`; started by the Scheduler job
  `careers-scanner-poll`. Each start also runs maintenance: email, clean-up, limits, retention, backup, backup check.
- Pause: `gcloud scheduler jobs pause careers-scanner-poll --location us-east4 --project sync-talent-atlas-scanner`;
  resume with `resume`. While paused, CVs stay quarantined and maintenance does not run.
- A document that cannot be scanned is retried for three days, then flagged for follow-up. Never release by hand.
- Virus signatures must be younger than 48 hours; an older set makes the scanner refuse.

## 8. Backup monitoring and disaster recovery
- Daily: encrypted database export and encrypted CV copies in Cloudflare R2; a backup check verifies them and the
  erasure records. A missing or invalid backup set-up is a **failed** run, never a silent success.
- Weekly look: the last runs of `cv_backup` and `backup_verify` succeeded with 0 failures;
  `bash deploy/careers-applications/gcp-operator.sh records` answers `"pending":0`.
- Recovery: `docs/careers/backup-and-recovery.md`. Never load an export without the erasure ledger built from the
  store and the statement about emergency notices; the tool refuses otherwise. A restore from a Supabase provider
  backup (Pro plan) is a recovery too: after it, erase again everything the erasure records name, before staff access.
- Drill before launch (done 22 Dec 2026, 21 of 21) and every six months: `gcp-operator.sh drill`.
- `CAREERS_BACKUP_KEY` is kept offline in two places. Without it no backup can be read.

## 9. Email
- Resend, sending-only key (do not widen it). Candidate confirmation and team notification; no CV, minimal data.
- A failed or unconfigured email is a failed run; the message stays queued and is retried. An email problem never
  loses an application.
- Delivery (bounces, complaints) is visible only in the Resend dashboard. Check it weekly at first.

## 10. Security incident
1. Contain: switch applications off (`docs/careers/proposed-native-switch-off.sql`, after putting native vacancies on
   hold), pause the Scheduler, and if an account is suspected, reset its password and remove its authenticators.
2. Preserve: do not delete logs or records; note times and what was seen.
3. Rotate the credentials that may be affected (section 12).
4. Assess what data and which people are affected; notify them without delay where their rights are significantly
   affected, as the Privacy Notice (section 11) promises. Legal advice decides on notifying an authority.
5. Record the incident and the correction in `docs/careers/deployment-register.md`.

## 11. Cost monitoring
- Monthly: Supabase invoice, Google Cloud billing report for the scanner project, Cloudflare R2 usage, Resend usage.
  Enter actual amounts in `docs/infrastructure-cost-register.md`. Annual ceiling MXN 200,000; any new paid service
  needs Elias's approval.
- Known recurring: Supabase Pro USD 25 a month base (active 22 Dec 2026, O). Controls: Supabase Spend Cap on; one
  project in the plan; scanner started only by its Scheduler job; R2 and Resend within their free allowances as long
  as the invoices show it. A compute add-on changes the Supabase amount: check the first invoice.

## 12. Credential rotation
| Credential | Where | After rotating |
| --- | --- | --- |
| `CAREERS_CRON_SECRET` | Supabase function secrets | operator commands ask for the new value |
| `CAREERS_R2_*` (4 values) | Cloudflare token, Supabase secrets | run `gcp-operator.sh records`; must answer configured |
| `CAREERS_RESEND_API_KEY` | Resend (sending only), Supabase secrets | next email run succeeds |
| `CAREERS_TURNSTILE_SECRET` | Cloudflare, Supabase secrets | one test of the form on a fictional vacancy |
| `CAREERS_LIMIT_KEY` | Supabase secrets | request limits start counting afresh |
| `CAREERS_BACKUP_KEY` | Supabase secrets, offline copies | **do not rotate** without a plan: older backups need the old key |
| Staff passwords and authenticators | Account Security | — |
Rotate at once after an incident or when someone with access leaves; otherwise yearly. Never paste a secret into chat or email.

## 13. Rollback and emergency shutdown
- Applications off: `proposed-native-switch-off.sql`. Public vacancy pages keep working.
- Scheduler: pause (section 7).
- Functions: redeploy the previous verified package with `supabase-deploy-package5.ps1` from that package's folder.
- Two-step enforcement: the rollback text at the end of `proposed-applications-migration-g.sql`. While enforcement is
  installed, never redeploy functions older than the final execution package: roll enforcement back first.
- Site: publish the previous version in Netlify.
- Every use is recorded in the deployment register.

## 14. Known limitations and accepted risks
- One Admin account; recovery through the second authenticator or the project owner (section 1).
- Client-transfer authorization and rights requests are manual workflows (sections 4, 5); deadlines tracked by hand.
- Emergency erasure during a backup outage was qualified in isolation only; the notice email is then the only
  evidence outside database and store (section 6).
- Email delivery (bounces, complaints) is visible only in the Resend dashboard.
- Not executed on hosted: infected file through the public form (server-side detection verified); S04, S05, S06, R01.
- The backup snapshot test E13 is timing-sensitive under load; thresholds unchanged.
- Session limits (12 hours, 1 hour idle) are set; their actual expiry was not tested.
- Three development-tool advisories remain; none is in a built file.
- Six database advisor notes, assessed as no or low risk (`package-6-final-report.md`).
Full register: `launch-readiness.md`.

## 15. Maintenance responsibilities
| When | What | Who |
| --- | --- | --- |
| Weekly | last `cv_backup` and `backup_verify` runs clean; `gcp-operator.sh records` answers `"pending":0`; Resend dashboard | Elias |
| Monthly | invoices into the cost register; staff register still correct; Supabase advisor | Elias |
| Every six months | recovery drill (`gcp-operator.sh drill`); dependency audit (`bun audit`) | Elias, Lovable |
| Yearly, and after an incident or a departure | credential rotation (section 12) | Elias |
| On a new Privacy Notice version | new `privacy-notice-vN.ts`, publish, register; never edit a published version | Elias, Lovable |
| Any hosted change | rehearsal, fingerprint, authorization, entry in the deployment register | Elias, Lovable |

## 16. Publication, activation and rollback
Sequence, commands, expected results and first-day checks: `launch-readiness.md` section 6. The Scheduler is resumed
and one clean maintenance cycle is seen before applications are switched on. Privacy Notice in force:
`ST-PRIVACY-CAREERS-v1.0` (full text only; no short form). A change of wording is a new version, published and then
registered; the old one is never edited. Rollback of each part: section 13. Order of rollback is the reverse of
activation: Scheduler paused, applications off, then the site, then (only if needed) enforcement before functions.

## 17. Production state at handover and first day
State on 22 Dec 2026, 23:41 UTC: applications on; Scheduler `careers-scanner-poll` enabled, every 15 minutes; two-step sign-in enforced; Privacy Notice `ST-PRIVACY-CAREERS-v1.0` (en, es) in force; no vacancy published; Netlify auto publishing locked.

Correction of 23 Dec 2026: the GO of 22 Dec is qualified. The staff screens still refused every native publication with a fixed rule, so no native vacancy could be published although the database switch was on. Corrected in the site: Publish and Reactivate for a native vacancy now follow the database switch `careers_native_applications_enabled()`, read with the staff member's own session (on focus, every minute, and again immediately before a publication); loading, a failed request or any answer that is not true/false blocks publication. The database trigger `careers_validate_job` remains the authority. Production GO needs this version published by hand in Netlify and the acceptance checklist of `launch-readiness.md` section 8.

First-day checklist (after the first real vacancy is active):
1. Open the vacancy page in a private window in both languages; the form shows and links to the full Privacy Notice.
2. After the first application: it appears in Applications, the CV shows Available only after the scan, and the candidate confirmation is sent.
3. Cloud Shell, once in the morning and once in the evening: `bash deploy/careers-applications/gcp-operator.sh records` (expect `pending: 0`, `store: available`) and `... reconcile` (expect `configured:true`, `failed:0` on every line). An HTTP 200 alone is not a pass.
4. Supabase usage page: no spend above the Pro base; Spend Cap still on.
5. Any failed run, `configured:false`, or pending erasure record: shut down as below and investigate before reopening.

Emergency shutdown, fastest first:
1. Put every active native vacancy on hold in the Admin portal (the form disappears at once).
2. Run `docs/careers/proposed-native-switch-off.sql` in the Supabase SQL editor (it refuses while a native vacancy is active, so do step 1 first).
3. Only if the scanner itself is the problem: `gcloud scheduler jobs pause careers-scanner-poll --location us-east4 --project sync-talent-atlas-scanner`. Pausing also stops email, clean-up and backup, so resume as soon as possible.

Rollback of earlier steps (sections 13 and 16) is unchanged. Never remove two-step enforcement before the functions are rolled back, and never use a provider restore without the erasure check of section 8.
