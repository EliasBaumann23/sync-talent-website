# Careers: launch readiness register (22 Dec 2026, UTC)

Status words: **deployed** (hosted), **verified** (checked on hosted), **locally tested**, **implemented** (code only),
**prepared** (not executed), **not tested**, **not built**. O = reported by Elias. Package 6 evidence and limitations:
`package-6-final-report.md`. Handbook: `operations-handbook.md`. The hosted project is closed; nothing here was deployed.
Operator steps, package and decisions of the final execution phase: `final-execution-package.md` (it supersedes sections 3 and 6 below where they differ).

## 1. Blocker register

| # | Requirement | Status | Evidence | Operator action left | Risk or limitation | Owner | Rollback |
| --- | --- | --- | --- | --- | --- | --- | --- |
| B1 | Privacy Notice v1.0 public in en and es | published and verified on the live site (22 Dec 2026, 21:53 UTC) | O: commit `0f22935` published by hand, lock on. Verified: both live texts at `https://sync-talent.io/careers/privacy` contain the approved wording exactly (whitespace-insensitive comparison of the whole text; checksums of the published source en `1fbfdee4…f32f`, es `2e8dd0dd…18e4`), version and date shown, 17 sections and 8 subsections each | — | — | Elias | publish `main@2008210` |
| B1a | Notice registered in the database | done and verified (22 Dec 2026, 21:53 UTC, authorized by Elias) | 2 rows added with the statements printed by `scripts/careers/privacy-notice.ts`; effective 2026-12-22 06:00 UTC; with the service's own ordering and the database's own selector (same ordering) v1.0 is the version in force for en and es; the two `ACCEPTANCE-TEST-1` rows (effective 2000-01-01) remain in the append-only table and are no longer selected | — | — | — | append-only; a newer version supersedes |
| B1b | Short-form notice in the form | DECLINED for this release (decision 22 Dec); not in the site | the form keeps its point-of-collection information: confidentiality sentence, direct link to the full notice, version and date, mandatory recruitment consent, separate optional unchecked Talent Pool consent, and the section 7 sentence that acceptance is not a client-transfer authorization | — | — | Elias | — |
| B1c | Client-transfer authorization record | manual written-consent workflow accepted for the initial release (decision 22 Dec) | consent records allow only `recruitment` and `talent_pool` | follow handbook section 4 (email plus note) | evidence lives in email and notes, not in a dedicated record | Elias | — |
| B1d | Rights-request register screen | manual workflow accepted for the initial release (decision 22 Dec) | table exists, no screen | handbook section 5 | deadlines tracked by hand | Elias | — |
| B2 | Two-step sign-in screens | live; used on hosted | O 22 Dec: two authenticators enrolled and tested; G5 confirmed (sign-out, sign-in with a code, Positions and Applications); sign-in again after the dashboard changes and after the password change | — | — | Elias | — |
| B2a | Backend enforcement (Migration G, staff functions) | installed and qualified on hosted, 22 Dec 2026 | functions deployed, 53 of 53 files match; fingerprint `0ffcdb61…adeb` equals the rehearsal; post-check as documented; Q01 to Q09 and F01 pass | — | acceptance scripts' temporary Admin cannot act without an authenticator | Elias, Lovable | rollback text in the migration file, then the functions (never the other way round) |
| B3 | Password rules, leaked-password check, session limits | done (O 22 Dec); advisor finding gone (verified 21:21 UTC) | O: length 12, four character classes, leaked-password protection, secure email and password change, current password required, time-box 12 h, inactivity 1 h, token 3600 s, refresh reuse 10 s with compromise protection; advisor now lists 6 findings, the leaked-password one is no longer among them | Site URL corrected to `https://sync-talent.io`, reset address in the redirect list, two-step sign-in on all six owner accounts (O 22 Dec 21:39 UTC); nine Lovable redirect entries remain, see section 6 | actual expiry of the session limits not tested | Elias | switch back in the dashboard |
| B4 | Supabase Pro | active (O 22 Dec), USD 25 a month base, Spend Cap on | operator report; not readable from here | enter the first invoice in the cost register | Micro compute completed (O): 1 GB, 60 connections, us-east-1 | Elias | downgrade at period end |
| B5 | Dependencies | implemented; locally tested; the 3 remaining advisories accepted (not in any built file) | 96 → 3 advisories (2 moderate, 1 low, development tools only); `/mcp` endpoint and its package removed (Elias's choice); build, 67 site tests, 7 browser checks | publish with the site | 3 remain (development tools) | Lovable | restore `package.json`, `bun.lock` |
| B6 | Handbook | done | `operations-handbook.md` | read and correct | — | Elias | — |
| B7 | Emergency erasure during a backup outage | isolated qualification accepted (decision 22 Dec) | section 5 | — | never exercised on hosted | Elias | — |
| B8 | Single Admin account | accepted for now (decision) | 1 account | two authenticators; owner dashboard recovery | one person | Elias | — |
| R1 | A03 through the form | not executed, accepted | server-side detection verified (T04) | — | — | — | — |
| R2 | S04, S05, S06, R01 | locally tested only, accepted | Package 6 report | — | — | — | — |
| R4 | Email delivery events | not verifiable with the restricted key, accepted | provider acceptance verified (T12) | Resend dashboard | — | Elias | — |
| R6 | Timing-sensitive backup check E13 | known limitation, accepted; thresholds unchanged | section 5 | — | may report fewer snapshots under load | — | — |
| R7 | Automatic publication by Netlify | closed: locked (O 22 Dec), production at `main@2008210` | operator report | every publication is a deliberate, authorized act | not readable from here | Elias | publish the previous deploy |
| R5 | Cloud cost from invoices | not verified | — | first invoices | — | Elias | — |

## 2. Staff access paths reviewed for two-step enforcement

| Path | Covered by |
| --- | --- |
| 29 access rules on staff tables | `careers_role()` (Migration G) |
| Staff checks inside 5 database triggers | `careers_role()` |
| Own row in the staff register | readable by the person only; no data beyond their role |
| `careers-staff` (CV download, erasure, records) | session check asks `careers_role()` for any session that is not two-step |
| `careers-apply` Admin gate for fictional vacancies | same session check |
| `careers_use_download_grant` | needs a token that only `careers-staff` creates and uses inside the function; never sent to the browser |
| Storage buckets | private, no access rules: reachable only through the functions |
| Password reset | needs a code when an authenticator is registered |
| Sessions opened before enforcement | their level stays "password only": refused (test G06) |

## 3. Dashboard checklist (Supabase → Authentication), one pass

1. Sign-up: confirm "Allow new users to sign up" is off. Anonymous sign-ins off.
2. Password: minimum length 12 or more; require lower case, upper case, digits and symbols.
3. Leaked-password protection: on (if the switch is locked, it needs Pro: do it after B4).
4. Multi-factor: authenticator app (TOTP) enabled; maximum factors per user at least 3.
5. Sessions (Pro if locked): time-box 12 hours; inactivity timeout 1 hour.
6. Email: confirm the reset link address `https://sync-talent.io/reset-password` is in the allowed redirect list.
7. Your own Supabase account: two-step sign-in on; recovery codes stored offline.
8. After step 2: change the Admin password once so that it meets the new rules.

## 4. Supabase Pro checklist (no purchase authorized)

- Price read today: from USD 25 a month, first project included, further projects in the organization from USD 10 a
  month; the plan is per organization. Included: 8 GB disk, 100 GB file storage, 250 GB egress; daily database backups
  kept 7 days; logs 7 days.
- Before upgrading: list the projects in the organization (each adds cost); keep the spend cap on.
- After upgrading: dashboard checklist items 3 and 5; note the invoice in the cost register.
- Not confirmed from the documentation read today: that leaked-password protection and session limits require Pro.
  The dashboard shows it on the switch itself.
- Provider backups do not include stored files; the encrypted R2 copy and export stay unchanged and independent.
- Erasure-safe recovery: a provider backup can be up to 7 days old and can contain people erased since. After any
  provider restore, before staff access is reopened: build the ledger from R2 (`backup-tool ledger`, with the notices
  statement) and erase again everything it names. The notice's 35-day statement covers the 7 days.

## 5. Emergency erasure: isolated qualification

Hosted qualification would require breaking the production backup configuration; not done, by instruction.
Isolated qualification (local simulation, fictional data, a backup store that refuses): backend check E19, passed in
both runs of 22 Dec 2026 (second run 49 of 49 and 18 of 18; in the first, E13 reported 7 snapshots instead of 10 under
load, with no inconsistent snapshot: the known timing sensitivity, threshold not relaxed) —
- refused without the Admin's explicit acknowledgement; refused when the notice email is not accepted (nothing changed);
- the notice carries identifiers only; the answer says "not complete";
- a recovery without the notice brings the person back (the risk, shown on purpose); with the notice the person
  stays erased; a damaged or duplicate notice stops the recovery tool; no ledger is produced without the notices statement;
- the next maintenance run writes the record and marks it late; completion survives removal of the copy.
Recovery drill R05 (hosted R2 data, isolated database, O): no ledger without the notices statement.
Remaining risk: the email is the only evidence outside database and store. Compensating controls: mailbox retention,
Admin-only use, the "not complete" answer, the weekly `records` check, handbook section 6.

## 6. Controlled launch: state, decision and sequence (22 Dec 2026, 21:45 UTC)

Three separate things: **technical readiness** (reached, subject to steps 1 to 3), **production activation** (not
started, steps 4 to 6), **first-day verification** (step 7). Every step keeps its own authorization.

Closed-state check, read 21:52 to 21:54 UTC: 1 account, 0 test identities, 2 authenticators, 1 active staff member,
vacancies 1 draft and 2 archived (none active, 0 public positions), applications off (`SELECT false`), enforcement
on, 0 stored files, 0 un-erased applications, candidates and documents, 0 open upload attempts, 0 open rights
requests, erasure ledger 16, latest run of all six maintenance processes succeeded with 0 failed (19:22 to 19:27 UTC,
Scheduler paused since), no failed run since the remediation. Email queue: 10 sent, 4 in the final state `dead`, all
belonging to erased fictional applications (nothing waiting). Notices: v1.0 in force for en and es. Consent rules
(code read): recruitment consent mandatory (the service records it only as given), Talent Pool consent a separate
optional box that starts unchecked, the form carries the notice's sentence that consent is not a client-transfer
authorization; consent records allow only `recruitment` and `talent_pool`. Pending erasure records and the backup
set-up answer are not readable from the database: last operator reading 0 pending and `configured:true`; both are
re-read in step 4. Recovery and non-resurrection: demonstrated, operator-run, on an isolated database with the
actual R2 export (drill 21 of 21, R05 included) and on hosted in the targeted acceptance (restore answers reported
by the operator); not an open blocker. Steps 1 to 3 below are DONE.

| # | Who | Step | Expected | Rollback |
| --- | --- | --- | --- | --- |
| 1 | Elias | Netlify: publish the publication commit by hand; the lock stays on | `/careers/privacy` shows version `ST-PRIVACY-CAREERS-v1.0`, effective 2026-12-22, in English and Spanish | publish the previous deploy (`main@2008210`) |
| 2 | Lovable | Compare both live texts with the approved texts (checksums), confirm the live deploy is the approved commit | both equal | — |
| 3 | Lovable, on authorization | Register both versions (`bun scripts/careers/privacy-notice.ts` prints the two statements; effective from 2026-12-22 06:00 UTC); confirm they are selected instead of `ACCEPTANCE-TEST-1` | 2 rows added; v1.0 selected for en and es | append-only; a newer version supersedes |
| 4 | Elias, on his own decision | Cloud Shell: `gcloud scheduler jobs resume careers-scanner-poll --location us-east4 --project sync-talent-atlas-scanner`; after 35 minutes Lovable reads the run register | `state: ENABLED`; a new succeeded run of the backup, backup check and email processes with 0 failed; scanner trigger answered | `gcloud scheduler jobs pause …` (same arguments) |
| 5 | Lovable, on authorization | `proposed-native-switch-on.sql`, unchanged | applications on; the form opens only for an active native vacancy | `proposed-native-switch-off.sql` |
| 6 | Elias, on separate authorization per vacancy | Approve and publish the first real native vacancy in the Admin portal (the JARVA draft is NOT covered) | vacancy public with an Apply button; form shows v1.0 | archive the vacancy |
| 7 | Elias, Lovable | First day: first application end to end (CV scanned and released, confirmation email received, notification received, download logged); Resend dashboard shows the two emails delivered; next backup run exports the application; Supabase and Google Cloud usage looked at | all seen | steps 5 and 4 in reverse |

Order rule: the Scheduler runs and one clean maintenance cycle is seen (step 4) before applications are switched on
(step 5), so scanning, backup, clean-up and email are working before a first application can exist. Stop at any step:
applications off, Scheduler paused (handbook section 13).

Redirect list. The site uses one address only: the password reset link, built from the address of the page the
request is made on. Production needs the Site URL `https://sync-talent.io` and `https://sync-talent.io/reset-password`,
nothing else. The nine Lovable entries are needed only to test a password reset from a Lovable preview or from
`mexico-talent-guide.lovable.app`; none is needed in production, and wildcard entries are the ones to remove first.
Recommendation: remove all nine (nothing removed; needs authorization and is done by Elias in the dashboard).

Password reset. The page asks for a new password of at least 12 characters and, with an authenticator registered,
for a code before the password is changed; the backend states any rule the password misses. NOT TESTED on hosted
with the new rules (it would change the Admin password): in particular whether the "current password required"
setting also applies to a reset link is unknown. If a reset link is ever refused, recovery stays possible through
the Supabase dashboard (handbook section 1); both authenticators stay registered.

## 7. Final technical acceptance (consolidated; no test repeated for this summary)

| Evidence | Result | Where |
| --- | --- | --- |
| Package 6 targeted hosted acceptance | 19 passed, 0 failed, 0 not executed | `package-6-targeted-acceptance-report.md` |
| Recovery drill, isolated database, actual R2 export | 21 of 21 (O) | deployment register |
| Encrypted CV restore; refusal for erased and infected documents | restored / refused / refused (O) | deployment register |
| Hosted antivirus qualification | test document reported infected, never released (T04) | targeted report |
| Migration G hosted qualification | Q01 to Q09, F01 | deployment register |
| Admin sign-in with a code, password change, sign-in again | successful (O) | deployment register |
| Closed state, read 21:21 UTC 22 Dec | 1 account, 0 test identities, 2 authenticators, 1 two-step session, 0 active vacancies, applications off, enforcement on, only `ACCEPTANCE-TEST-1` notices recorded | this register |

Limitations kept as documented: A03 through the form not executed; S04, S05, S06, R01 local only; emergency erasure
during a backup outage local only (section 5); email delivery events and inbox receipt not verifiable from here;
E13 timing sensitivity; session-limit expiry not tested; password reset not tested on hosted with the new rules; Scheduler, Netlify and Supabase
plan state are operator reports; cloud cost from invoices not verified. Advisor (21:21 UTC): 6 security findings,
assessment unchanged from `package-6-final-report.md` (2 no risk, 4 low); 9 performance notes, not blocking.

## 8. Final decision and activation (22 Dec 2026, 23:41 UTC)
**Decision: GO.** Native candidate applications are switched on (verified 23:41:11 UTC). No vacancy is published; the form is reachable only once an Admin makes a native vacancy active. Evidence: deployment register, entry of 23:41 UTC.

Blockers B1–B8: none open. Remaining operational limitations (unchanged, see handbook section 14): one Admin only; email delivery confirmed by provider acceptance, not by inbox; emergency erasure qualified in isolation only; provider restore must pass the erasure check before use; timing-sensitive backup test (E13); six advisor findings assessed as no or low risk; three development-only advisories; `ACCEPTANCE-TEST-1` notices remain in the permanent table, superseded by v1.0; Micro compute upgrade and session-limit expiry operator-reported, not verified.

Outstanding operator responsibilities: publish the first real vacancy (separate decision; JARVA not included); first-day checks (handbook section 17); keep Netlify auto publishing locked and publish by hand; monthly cost and Spend Cap review; documented client-presentation authorization and rights requests handled manually.

## 8. Native publication controls: defect and revised acceptance (23 Dec 2026)

Status: **READY FOR CONTROLLED DEPLOYMENT**; production GO withheld until the steps below are done.
Defect: `publicationBlocked` in `src/lib/careers/model.ts` returned true for every native vacancy, so the positions list, the editor and the preview refused publication regardless of the switch. Not caught on 22 Dec because no native publication was exercised after activation.
Correction (site only; no database, function, permission or notice change): `nativeAvailabilityQuery` / `useNativeAvailability` / `confirmNativeAvailability` in `src/lib/careers/data.ts` read the existing switch; `nativeAvailability`, `publicationBlocked`, `positionActions`, `nativeMessages`, `publicationRefused` in `model.ts`; `JobEditor`, `AdminPositions`, `JobView` (preview only) use them. Public page and form unchanged.
Evidence: 78 of 78 site tests, type check and production build passed; hosted read 23 Dec: signed-in staff may call the switch, anonymous may not, and the trigger `careers_validate_job` checks it. NOT EXECUTED: the staff screens in a browser (two-step sign-in cannot be passed from here) and any real publication.
Rollback target: Netlify deploy of `0f22935` (Deploys, open that deploy, "Publish deploy").

Production acceptance after manual publication (operator):
1. Admin portal, Positions: the OMP draft shows Publish; Edit shows "Native applications are switched on…" and an enabled Publish button; Preview shows the same sentence. Do not confirm publication.
2. Network panel: a request `careers_native_applications_enabled` answers `true`.
3. JARVA and the archived fictional vacancies unchanged; an external draft, if any, still offers Publish.
4. Only after separate authorization: publish OMP, open `/careers/<slug>` and `/careers/<slug>/apply` in a private window in both languages (form and Privacy Notice link shown), pause it and confirm the form is replaced by the closed message, then reactivate.

