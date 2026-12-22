# Careers: launch readiness register (22 Dec 2026, UTC)

Status words: **deployed** (hosted), **verified** (checked on hosted), **locally tested**, **implemented** (code only),
**prepared** (not executed), **not tested**, **not built**. O = reported by Elias. Package 6 evidence and limitations:
`package-6-final-report.md`. Handbook: `operations-handbook.md`. The hosted project is closed; nothing here was deployed.
Operator steps, package and decisions of the final execution phase: `final-execution-package.md` (it supersedes sections 3 and 6 below where they differ).

## 1. Blocker register

| # | Requirement | Status | Evidence | Operator action left | Risk or limitation | Owner | Rollback |
| --- | --- | --- | --- | --- | --- | --- | --- |
| B1 | Privacy Notice v1.0 public in en and es | implemented, not published; locally tested | wording equals the documents word for word (checksums en `1fbfdee4…f32f`, es `2e8dd0dd…18e4`); page shows no notice | legal approval; authorize publication date (layout correction approved 22 Dec) | checksums change if a word changes | Elias | remove the published entries, republish |
| B1a | Notice registered in the database | prepared | `scripts/careers/privacy-notice.ts` prints the statement | authorize after publication | form stays closed until registered | Elias, Lovable | none needed (append-only; a newer version supersedes) |
| B1b | Short-form notice in the form | wording proposed (`privacy-notice-simplified-v1-proposal.md`), not approved, not in the site | form shows the confidentiality sentence, a link, the version, both consents and one sentence quoted from section 7 | supply the short-form wording if legal requires it | — | Elias | — |
| B1c | Client-transfer authorization record | manual written-consent workflow accepted for the initial release (decision 22 Dec) | consent records allow only `recruitment` and `talent_pool` | follow handbook section 4 (email plus note) | evidence lives in email and notes, not in a dedicated record | Elias | — |
| B1d | Rights-request register screen | manual workflow accepted for the initial release (decision 22 Dec) | table exists, no screen | handbook section 5 | deadlines tracked by hand | Elias | — |
| B2 | Two-step sign-in screens | implemented; locally tested in part | 5 unit tests; pages redirect without a session (browser); enrolment and code entry **not tested** against the real sign-in service | publish the site (needs authorization); enrol two authenticators; test recovery | first real use is the hosted enrolment | Lovable, Elias | previous site version |
| B2a | Backend enforcement (Migration G, staff functions) | prepared with rehearsal, post-check, hosted qualification and package; locally tested | `tests/careers/mfa`: 17 of 17 (database), 9 of 9 (functions) | authorize function deployment, hosted rehearsal, then Migration G | acceptance scripts' temporary Admin will need an authenticator afterwards (not built) | Lovable | rollback text in the migration file |
| B3 | Password rules, leaked-password check, session limits | not done | read-only check: sign-up off, anonymous off | dashboard checklist, section 3 | plan requirement for two controls not confirmed | Elias | switch back in the dashboard |
| B4 | Supabase Pro | not purchased | pricing read today | section 4 | Free pauses after a week of inactivity | Elias | downgrade at period end |
| B5 | Dependencies | implemented; locally tested; the 3 remaining advisories accepted (not in any built file) | 96 → 3 advisories (2 moderate, 1 low, development tools only); `/mcp` endpoint and its package removed (Elias's choice); build, 67 site tests, 7 browser checks | publish with the site | 3 remain (development tools) | Lovable | restore `package.json`, `bun.lock` |
| B6 | Handbook | done | `operations-handbook.md` | read and correct | — | Elias | — |
| B7 | Emergency erasure during a backup outage | isolated qualification accepted (decision 22 Dec) | section 5 | — | never exercised on hosted | Elias | — |
| B8 | Single Admin account | accepted for now (decision) | 1 account | two authenticators; owner dashboard recovery | one person | Elias | — |
| R1 | A03 through the form | not executed, accepted | server-side detection verified (T04) | — | — | — | — |
| R2 | S04, S05, S06, R01 | locally tested only, accepted | Package 6 report | — | — | — | — |
| R4 | Email delivery events | not verifiable with the restricted key, accepted | provider acceptance verified (T12) | Resend dashboard | — | Elias | — |
| R6 | Timing-sensitive backup check E13 | known limitation, accepted; thresholds unchanged | section 5 | — | may report fewer snapshots under load | — | — |
| R7 | Automatic publication by Netlify | **open: owner decision** | `final-execution-package.md` section 2 | lock auto publishing or accept it | every saved change may go live by itself | Elias | publish the previous deploy |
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

## 6. Publication and activation checklist (each step needs Elias's authorization)

1. Publish the site (dependency updates, two-step screens, endpoint removed). Rollback: previous version.
2. Elias signs in, registers two authenticators, tests sign-out and sign-in with each, and the recovery by removing one.
3. Deploy the staff functions with the session check (new verified package). Rollback: previous package.
4. Supabase Pro; dashboard checklist.
5. Hosted rehearsal of Migration G (rolled back), then Migration G; fingerprint recorded. Check: a password-only
   session is refused by the portal and by `careers-staff`.
6. Legal approval of the notice; publish it with the date; register the version; check both languages are in force.
7. Closed-state check: applications off, no fictional vacancy active, 0 pending erasure records, last backup run clean.
8. Applications on, first real native vacancy approved and published.
9. Production Scheduler resumed.
10. First day: one run of every maintenance process succeeded; first application seen end to end; email received.
Stop at any step: applications off and Scheduler paused (handbook section 13).
