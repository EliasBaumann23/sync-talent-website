# Careers: final execution package (22 Dec 2026, UTC)

One operator-ready package for the remaining steps. Nothing in it has been executed on the hosted project; the hosted
project is closed. Archive: `careers-final-execution-package.zip` (checksum in the deployment register and inside,
`SHA256SUMS.txt`). Evidence reused, not repeated: `package-6-final-report.md`, `launch-readiness.md`, `operations-handbook.md`.

Owner decisions of 22 Dec 2026 recorded: section-3 layout correction approved; manual workflows accepted for
client-transfer authorization and rights requests; three development-tool advisories accepted; isolated emergency-erasure
qualification accepted; the timing-sensitive backup check (E13) is a known limitation, thresholds unchanged; no second
Admin; Supabase Pro to be purchased by the owner.

## 1. Closed state read on 22 Dec 2026, about 19:55 UTC (read-only)

| Item | Observed |
| --- | --- |
| Native applications | off |
| Vacancies | 3: two fictional (`acceptance-test-run-1`, `-2`), archived; one real, draft, External. None active, none Native and active |
| Sign-in accounts, active staff | 1, 1 (Admin) |
| Confirmed authenticators | 0 (`mfa-qualify.ts status`: NOT READY, as expected before enrolment) |
| `careers_role()` | the definition of 7 Dec 2026 (no two-step condition); equals the rollback text of Migration G |
| Privacy Notices registered | only the fictional `ACCEPTANCE-TEST-1` (en, es) |
| Production Scheduler | not readable from here; last reported PAUSED by Elias (22 Dec, `stop`) |

## 2. Website publication scope

**Finding that needs an owner decision.** The deployment register records (Package 6) that Netlify redeploys the site
from the connected repository on every saved change. If that is still so, publication is not a separate step: every
saved change of this project goes live by itself, including the changes of the final mandate. Observed at 19:56 UTC:
`https://sync-talent.io/admin/login` served entry files of which 1 of 5 equals a build of the current source, and
`/two-step` answered with the home page; so the final-mandate version was not live six minutes after it was saved.
Whether a deployment was pending, or automatic publishing is off, is NOT VERIFIED (Netlify is not readable from here).
Owner action: Netlify → Deploys. To make publication an explicit step, use "Lock to stop auto publishing" on the
current deploy, and publish a later deploy with "Publish deploy" when authorized.

What a publication of the current source contains, compared with the version reviewed for Package 6:

| Change | Visible to the public | Check (this build) |
| --- | --- | --- |
| Package updates (`zod`, `seroval`, `vite`, indirect packages) | no | build, 67 site tests, 7 browser checks (earlier today) |
| `/mcp` and `/.well-known/oauth-protected-resource` removed | answers 404 | 404 locally; live already answers 404 |
| Two-step sign-in screens: `/two-step`, redirects from `/admin/login` and `/admin`, Account Security section, code on password reset | staff only | 5 unit tests; not tested against the real sign-in service |
| Privacy Notice v1.0 text | **not contained** | none of four phrases of the notice is in any built file; `publishedNotices` is empty; `/careers/privacy` shows no notice |
| One sentence quoted from section 7 of the notice, in the application form's wording | **contained in a script file, not shown**: the form does not open while applications are off and no notice is in force | present in the form bundle |
| Simplified notice | not contained (document only) | — |
| Native application form | **stays closed**: the switch is in the database (off) and is not part of the site | switch read: off |
| Development previews, fictional fixtures | not contained | no fixture text in the build |
| Development-tool advisories (`minimatch`, `@babel/core`) | not reachable in production | neither package is in any built file; they belong to the linter and the build tools |

Rollback of a publication: Netlify → Deploys → the previous deploy → "Publish deploy".
Effect on the Admin once the screens are live: after the password the portal sends him to `/two-step` to register an
authenticator. Nothing is enforced by the backend yet. If registration fails on the live site, publish the previous
deploy and tell Lovable; access by password then works as before.

## 3. Two-step sign-in: enrolment and recovery (Elias)

Before starting: Supabase dashboard → Authentication → Multi-Factor: "TOTP (App Authenticator)" enabled, maximum
factors per user 3 or more (not readable from here). Two authenticator apps on two different devices (or one app and a
password manager with one-time codes, kept on a different device).

1. `https://sync-talent.io/admin/login`: email and password. The page "Private access" asks to register the first
   authenticator: scan the code (or type the manual entry key), enter the six-digit code, "Confirm authenticator".
2. Admin → Account Security → Two-step sign-in: add the second authenticator on the second device the same way.
3. Sign out. Sign in with the code of authenticator 1. Sign out. Sign in with the code of authenticator 2.
4. Recovery test: signed in through authenticator 2, remove authenticator 1 under Account Security, sign out, sign in
   with authenticator 2, register authenticator 1 again. End state: **two** authenticators. The last one cannot be removed.
5. Tell Lovable "two authenticators registered"; Lovable runs the read-only `status` (must say READY).

Recovery afterwards:
- One device lost: sign in with the other, remove the lost one, add a new one.
- Both lost: the project owner opens the Supabase dashboard → Authentication → Users → the person → removes the
  factors; the person signs in with the password and registers again at `/two-step`. Do this only while the person is
  present and identified, and change the password in the same sitting: for that moment the password alone is enough to
  register an authenticator. Record date, person and reason in the deployment register.
- The portal itself unusable after enforcement: the owner runs the rollback text at the end of
  `proposed-applications-migration-g.sql` in the SQL editor. It needs no staff sign-in.

## 4. Staff backend package

| Item | Value |
| --- | --- |
| Functions | `careers-scanner`, `careers-housekeeping`, `careers-staff`, `careers-apply` (the script deploys and verifies all four) |
| Change against the deployed package `careers-package-6-remediation-final.zip` (SHA-256 `3d52a2b5…518b`) | exactly one file of 26: `_shared/careers/session.ts` (loaded by `careers-staff` and `careers-apply`). Listed with both checksums in `SOURCE-COMPARISON.txt` |
| Deployment script | `supabase-deploy-package5.ps1`, byte-identical to the one used on 22 Dec |
| Behaviour before Migration G | unchanged: a password-only staff session is accepted after the database confirmed the role (test M03) |
| Behaviour after Migration G | a password-only session is refused (M04, M05); the check fails closed if the database cannot answer (M07) |
| Local tests | session check 9 of 9; backend suite 49 of 49 and 18 of 18 (earlier today, same source) |

Deploy (Windows PowerShell, after authorization): check the archive's SHA-256, extract, then from the extracted folder
`.\deploy\careers-applications\supabase-deploy-package5.ps1`. Expected last lines: `SOURCE COMPARISON PASSED: all 53
required files of 4 functions …`, three type-only modules "not stored", `Deployed and verified`.
Rollback **before** Migration G: the same command from the folder of `careers-package-6-remediation-final`.
Rollback **after** Migration G: first the rollback text of Migration G, then the functions. Never the other way round:
the earlier functions accept a password-only session for CV download and erasure. Never `-Rollback` (that returns to
the state before Package 5).

## 5. Migration G: prerequisites, rehearsal, execution, qualification, rollback

Prerequisites, each one a stop if not met:
1. The live site has the two-step screens (otherwise nobody can reach a two-step session: portal lockout).
2. `mfa-qualify.ts status` says READY (every active staff member has an authenticator, an Admin has two). The
   migration checks the same and refuses otherwise.
3. The new functions are deployed and `-VerifyOnly` from this package says PASSED (otherwise CV download and erasure
   would stay open to a password-only session: unprotected path).
4. Applications off, Scheduler paused, no fictional vacancy active.

| # | Who | Action | Expected |
| --- | --- | --- | --- |
| G1 | Elias, SQL editor | `migration-b-fingerprint.sql` | a fingerprint: keep it |
| G2 | Elias, SQL editor | `migration-g-hosted-rehearsal.sql`, whole file | an error line `REHEARSAL_RESULT passed: … Fingerprint before: X ; with enforcement: Y . Nothing was kept.` X equals G1 |
| G3 | Lovable, after authorization | `proposed-applications-migration-g.sql`, unchanged | `two-step sign-in enforced` |
| G4 | Lovable | `migration-g-postcheck.sql`, `migration-b-fingerprint.sql` | values as documented in the file; fingerprint equals Y |
| G5 | Elias | sign out, sign in with a code; open Positions and Applications | works. A browser tab left open from before must sign in again |
| G6 | Lovable, after authorization | `mfa-qualify.ts prepare`, `mfa-qualify-open.sql`, `run`, `mfa-qualify-close.sql`, `finish` | Q01 to Q09 and F01 pass |

Hosted qualification (G6), one temporary Editor identity, no candidate data: password-only session has no role (Q01),
reads no vacancy (Q02), is refused by `careers-staff` (Q03); authenticator registered, session becomes two-step (Q04);
two-step session has its role and reads (Q05) and is accepted by `careers-staff` (Q06); earlier and new password-only
sessions stay closed (Q07); with the password alone no further authenticator can be registered (Q08) and none removed
(Q09). Q08 and Q09 test the sign-in service itself; a failure there is a security finding and stops the launch.
Tested here: the code generator against the published test vectors, the refusal without authorization, `status`
against hosted (read-only). The other phases are NOT TESTED: no sign-in service exists in the local simulation.
Local database tests of the migration, rehearsal file, post-check and rollback: 17 of 17 (`tests/careers/mfa/migration-g.sh`).

Rollback of enforcement: the commented text at the end of the migration file, run by the owner in the SQL editor;
afterwards the fingerprint equals G1. Known consequence of enforcement: the acceptance scripts' temporary Admin cannot
act without an authenticator; they are not needed for launch.

Why this order cannot lock the Admin out or leave a path open:
- Enforcement is one function. Before it changes, the database itself proves that two authenticators exist.
- The way back (rollback text, removing factors in the dashboard) needs the project owner's Supabase account, not a staff sign-in.
- From the moment of G3 every staff path asks the same function: 29 access rules, 5 triggers, `careers-staff`,
  the Admin gate of `careers-apply`. Buckets have no access rules. The download token never reaches the browser.
- Until G3 the state is today's state (password only): not worse at any step.

## 6. Supabase dashboard checklist (one pass per part)

Part A, before enrolment (no plan change needed as far as read):
1. Authentication → Sign In / Providers: "Allow new users to sign up" off (read today: off); anonymous sign-ins off; email only.
2. Authentication → Multi-Factor: TOTP enabled; maximum factors per user 3 or more.
3. Authentication → Policies/Passwords: minimum length 12; lower case, upper case, digits and symbols required.
4. Authentication → URL Configuration: `https://sync-talent.io/reset-password` in the redirect list.
5. Your own Supabase account: two-step sign-in on; recovery codes offline. This account can undo everything above.

Part B, after the owner upgraded to Pro (price and organization scope confirmed by the owner; not purchased by Lovable):
6. Leaked-password protection on.
7. Sessions: time-box 12 hours; inactivity timeout 1 hour.
8. Change the Admin password once so that it meets the new rules (a code is asked).
9. Billing: spend cap on; list the projects in the organization; first invoice into `docs/infrastructure-cost-register.md`.
10. Tell Lovable "dashboard done": Lovable re-runs the advisor (leaked-password finding must be gone).
Not confirmed from documentation: that items 6 and 7 need Pro; the switch itself shows it.

## 7. Simplified Privacy Notice

Exact English and Spanish wording for approval: `privacy-notice-simplified-v1-proposal.md` (367 and 390 words). Not
published, not in the site. Four points for legal approval are listed at its top.

## 8. Ordered remaining operator actions

| # | Who | Action | Needs |
| --- | --- | --- | --- |
| 1 | Elias | Netlify: decide automatic publishing (section 2); confirm which version is live | — |
| 2 | Elias | Authorize the site publication (or confirm it happened by itself) | owner authorization |
| 3 | Elias | Dashboard Part A | — |
| 4 | Elias | Enrol two authenticators and run the recovery test (section 3) | 2 |
| 5 | Lovable | `status` (read-only) → READY | 4 |
| 6 | Elias | Deploy the staff backend package (section 4) | owner authorization |
| 7 | Elias | G1, G2 | 5, 6 |
| 8 | Lovable | G3, G4 | owner authorization, 7 |
| 9 | Elias, Lovable | G5, G6 | owner authorization for G6 |
| 10 | Elias | Supabase Pro, dashboard Part B | owner's purchase |
| 11 | Elias | Legal approval of the full and the simplified notice | — |
| 12 | Lovable | Publish and register the notice with its date; simplified notice into the form | owner authorization, 11 |
| 13 | Lovable | Final technical acceptance (closed-state check, advisor, read-only endpoint checks), final report, handover | 8 to 12 |
| 14 | Elias | Activation (applications on, first real native vacancy, Scheduler): `launch-readiness.md` section 6, steps 7 to 10 | separate authorization |

Stop at any step: applications stay off and the Scheduler stays paused; nothing above opens them.
