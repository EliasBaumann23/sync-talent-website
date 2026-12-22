# Careers: security, compliance and launch readiness (22 Dec 2026, UTC) — preparation only

Read-only investigation. Nothing was changed on the hosted project, in sign-in settings or in the site's packages.
V = verified today; NV = not verified; O = reported by Elias. Evidence and limitations of Package 6:
`package-6-final-report.md`.

## 1. Staff security

Current state:

| Control | State | Class |
| --- | --- | --- |
| Public sign-up | off (`disable_signup: true`) | V |
| Anonymous sign-in | off; only email and password is enabled | V |
| Accounts | 1 (Elias), email confirmed, no anonymous account | V |
| Second factor | none registered; both open sessions are single-factor | V |
| Session time limit | none set on the open sessions | V |
| Leaked-password check | off | V |
| Password length and character rules | not readable from here | NV (dashboard) |
| Staff rights | 29 of 41 access rules and 5 database checks depend on `careers_role()`; `careers-staff` checks the caller's session | V |

Plan for mandatory two-step sign-in (authenticator app, TOTP), in four steps, each reversible:

1. **Site (no enforcement yet):** enrolment screen in Admin settings (QR code, confirm with a code), a code prompt
   after the password at sign-in, and a notice while a staff member has no second factor. Rollback: previous site version.
2. **Enrolment:** every staff member registers **two** authenticators (two devices or apps). Verified in the
   database: each active staff member has two confirmed factors and one two-factor session.
3. **Backend enforcement (one database step and one function change):** `careers_role()` returns a role only for
   a two-factor session, which covers all 29 rules and 5 checks at once; `careers-staff` refuses single-factor
   sessions. The step refuses to run unless every active staff member has a confirmed factor. Rollback: the previous
   function text, kept in the same file.
4. **Recovery and lockout prevention:** the second authenticator is the normal recovery. Last resort: the Supabase
   project owner removes a lost factor in the dashboard (Users), then the person enrols again; this is logged. A
   second Admin account is recommended (decision). The Supabase dashboard account itself must have two-step sign-in.

Affected tests (must be repeated, local): staff screens, backend staff path, and the acceptance scripts' temporary
Admin, which must then enrol a factor. Hosted: one sign-in and one refused single-factor call.

| Needs Supabase Pro | Manual dashboard action (any plan) | In the project (authorization needed) |
| --- | --- | --- |
| leaked-password check (NV: the page text was cut off in today's read); session time limit and inactivity timeout (NV) | password minimum length and character rules; confirm sign-up stays off; two-step sign-in for the dashboard account; removing a lost factor | steps 1 and 3 above |

Authenticator-app two-step sign-in itself needs no paid plan (NV against the pricing page; the paid add-on listed
there is "Advanced MFA").

## 2. Dependencies

`bun audit` today: 96 advisories in 26 packages (4 critical, 38 high, 47 moderate, 7 low).

| Group | Packages (installed) | Worst | Reaches production? |
| --- | --- | --- | --- |
| A. Site's public MCP endpoint (`@lovable.dev/mcp-js` 0.23.0, a production dependency) | `@modelcontextprotocol/sdk` 1.28.0 (6 advisories, e.g. GHSA-46jr-4wx8-v453, GHSA-f897-62hf-6gxq), `cross-spawn` 7.0.6 (GHSA-ghv9-86vm-4v8m, critical, Windows only), `proxy-addr` 2.0.7 (GHSA-jqcg-44mw-7w3h, critical), `body-parser` 2.3.0, `fast-uri` 3.1.3, `ip-address` 10.2.0, `hono` 4.12.30, `@hono/node-server` 1.19.14, `qs` 6.15.3 | critical | Partly. The endpoint is public and serves public site content only. Realistic effect: the endpoint could be made slow or unavailable. No path to candidate data: the site server holds no backend key. Which of these modules the built site actually loads: NV |
| B. Direct production packages | `zod` 4.4.3 (GHSA-mrhx-c7xc-m3w5, high), `seroval` 1.6.8 (GHSA-f86p-h4j2-7qgj, GHSA-9wx9-5pv9-3349) | high | Yes: form validation and page data |
| C. Framework build chain (via TanStack, Tailwind) | `js-yaml` 4.1.1, `browserslist` 4.28.2, `source-map-js` 1.2.1, `semver` 6.3.1, `baseline-browser-mapping`, `postcss`, `nanoid`, `brace-expansion` | high | Build time only |
| D. Development tools | `vite` ^8.0.16 (GHSA-p4f5-76q4-ffq7, critical: development server), `launch-editor`, `shell-quote`, `ws`, `esbuild`, `minimatch`, `@babel/core` | critical | No: development server only |

The Edge Functions (Deno) and the scanner container (Python) are separate and not covered by this check.

Smallest safe remediation, tried on a copy outside the project (lockfile only):

- **Step 1 (recommended):** update the indirect packages inside the version ranges their parents already allow,
  plus `zod` 4.6.6 and `seroval` 1.6.11. No major version, no parent package changes. Result on the copy: 96 → 17
  advisories (1 critical, 5 high, 8 moderate, 3 low); groups B and C cleared, group A except the MCP library.
  ```
  bun update --ignore-scripts --recursive cross-spawn proxy-addr body-parser fast-uri ip-address hono @hono/node-server qs js-yaml browserslist source-map-js semver baseline-browser-mapping seroval zod brace-expansion minimatch nanoid postcss ws shell-quote launch-editor
  bun add zod@4.6.6 seroval@1.6.11
  ```
- **Step 1b (optional, development only):** `bun update vite` inside `^8` (fixed in 8.1.7) clears the remaining critical.
- **Step 2 (decision):** the 6 MCP library advisories remain because `@lovable.dev/mcp-js` pins it up to 3.0.0;
  only 3.7.x carries the fixed library. That is a jump of three major versions. Options: (a) upgrade and re-test the
  endpoint, (b) accept the risk for a public, read-only endpoint, (c) remove the endpoint. Not part of step 1.

Regression after step 1: build; site tests; staff screens; application form validation (browser and staged rules);
one request to the MCP endpoint's tool list; the public Careers pages. Backend suites are not affected (separate
runtime) and are not repeated. Rollback: restore `package.json` and `bun.lock` from the previous commit and
reinstall; nothing hosted changes until the site is published.

## 3. Privacy Notice (texts to come from Elias)

Already built (V in the database: notices are append-only, stamped, with version, language, effective date,
checksum and address; consent records store notice, language, purpose, action and time). Requirements:

1. From Elias, per language: final text, one version label for both, effective date (`privacy-notice-format.md`).
2. Texts added exactly as supplied; a published version is never edited.
3. Site published; `/careers/privacy` shows the version in force.
4. Version registered in the database with the checksum of the published text (authorization needed).
5. Check before activation: the real version, not `ACCEPTANCE-TEST-1`, is the one named by the application service
   for both languages; the form refuses to open if text and checksum differ.
6. The fictional notice records stay (append-only, dated 1 Jan 2000); they are never published.
7. The text must match what the system does: retention periods, backups keeping data up to 35 days after erasure,
   provider names and countries, withdrawal and erasure. If Supabase Pro is adopted, its 7-day provider backups
   fall inside that period.

## 4. Supabase: Free to Pro, immediately before launch (not authorized)

- Cost: from USD 25 a month, first project included; further projects in the same organization from USD 10 a month.
  The plan applies to the whole organization. Usage above the included amounts is billed; not expected at this scale.
- Gains: no pausing after a week of inactivity; daily database backups kept 7 days; log retention 7 days.
- Does not cover: stored files. The encrypted R2 copy and export stay as they are.
- Operator actions: check which projects are in the organization; upgrade; keep the spend cap on (NV); switch on
  the leaked-password check and session limits; note the first invoice in the cost register.
- Operational rule: a restore from a provider backup can bring back erased data, so it must go through the same
  ledger scrub as a recovery from R2. To be written into the handbook.
- Rollback: downgrade at the end of a billing period; no data change.
- Alternative: stay on Free with the scanner's regular trigger as activity. Whether that prevents pausing is NV.

## 5. Launch-blocker register

| # | Item | Type | Owner | Status |
| --- | --- | --- | --- | --- |
| B1 | Real Privacy Notice, en and es, published and registered | compliance | Elias (text), Lovable | open, blocking |
| B2 | Two-step sign-in for staff, enforced in the backend | security | Lovable, Elias (enrolment) | open, blocking |
| B3 | Password rules and leaked-password check | security | Elias (dashboard) | open, blocking; part needs B4 |
| B4 | Supabase plan decision | cost | Elias | open, blocking |
| B5 | Dependency step 1; decision on step 2 | security | Lovable, Elias | open, blocking for publication |
| B6 | Operational handbook | documentation | Lovable | open, blocking |
| B7 | Frontend publication plan and activation checklist with rollback per step; function fingerprint re-run | launch | Lovable | open, blocking |
| B8 | Second Admin account or documented single-Admin recovery | risk decision | Elias | open |
| R1 | A03 through the form not executed | accepted limitation | — | recorded |
| R2 | S04, S05, S06, R01 local only | accepted limitation | — | recorded |
| R3 | Emergency erasure during a backup outage local only; depends on the team mailbox keeping mail | risk decision | Elias | open |
| R4 | Email delivery not verifiable with the restricted key (stays restricted) | accepted limitation | — | recorded |
| R5 | Cloud cost not read from an invoice | follow-up | Elias | open, not blocking |

Activation sequence (each step needs authorization): B5 → B2 steps 1 and 2 → B1 texts and publication → B4 and B3 →
B2 step 3 → B1 registration → fingerprint and closed-state check → applications on with the first real native vacancy
→ production Scheduler on → first-day checks. Rollback at any point: `acceptance-emergency-stop.sql` logic
(applications off) and pausing the Scheduler.

## 6. Estimated credits

| Area | Ceiling | Estimate |
| --- | --- | --- |
| Privacy Notice and compliance | 5 | 2 to 3 |
| Staff security | 6 | 6 to 9 (enforcement touches the acceptance scripts) |
| Dependencies, step 1 with regression | 10 | 2 to 4; step 2 upgrade, if chosen, 4 to 8 more |
| Handbook and documentation | 5 | 3 to 4 |
| Launch readiness and activation | 7 | 4 to 6 |
