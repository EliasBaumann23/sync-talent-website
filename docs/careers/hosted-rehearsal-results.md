# Hosted Careers rehearsal — December 8, 2026

## Outcome

**56 assertions PASS; 0 FAIL; 0 NOT EXECUTED in the completed SQL rehearsal.**

Two fictional identities were created through Supabase Auth's administrator API, not direct writes to `auth.users`. Role records, client, vacancy, public projection and events existed only inside the rehearsal transaction. Both identities were subsequently deleted through Supabase Auth.

The first attempt stopped at the named-client approval step because the test attempted to change identity and approve publication together. That incomplete attempt is **not** counted as a successful rehearsal. Its writes rolled back. The corrected attempt saved identity in a non-active state, approved separately, then published, matching the existing database trigger. No schema change was needed.

Both completed test batches reached `END_OF_REHEARSAL_REACHED` and deliberately raised `P0001 REHEARSAL_RESULT`. These tool errors are the intended rollback mechanism, not unexpected failures.

## Individual results

| ID | Assertion | Result |
|---|---|---|
| T01 | Admin role resolves correctly | PASS |
| T02 | Editor role resolves correctly | PASS |
| T03 | Admin creates a client | PASS |
| T04 | Editor cannot create a client; 42501 RLS | PASS |
| T05 | Editor creates a confidential draft | PASS |
| T06 | Editor edits draft content | PASS |
| T07 | Editor cannot publish; expected Draft-only trigger error | PASS |
| T08 | Editor cannot expose salary; expected sensitive-settings error | PASS |
| T09 | Editor cannot approve named identity; expected sensitive-settings error | PASS |
| T10a | Reject incomplete salary bounds | PASS |
| T10b | Reject maximum below minimum | PASS |
| T10c | Reject missing salary currency | PASS |
| T10d | Reject NaN salary | PASS |
| T10e | Reject negative salary | PASS |
| T10f | Reject unsupported salary period | PASS |
| T11 | Reject confidential client name in otherwise valid public content | PASS |
| T12 | Reject publishing with past expiration | PASS |
| T13 | Admin publishes and first-publication date is assigned | PASS |
| T14 | Actual anonymous database role has no inherited Admin JWT identity | PASS |
| T15 | Active fictional vacancy appears in anonymous public feed | PASS |
| T16 | Confidential identity, website, logo, notes and internal client ID absent | PASS |
| T17 | Hidden numerical salary bounds, currency, period and notes absent | PASS |
| T18 | Attempts to overwrite first-publication date do not change it | PASS |
| T19 | Editor cannot edit active vacancy; zero eligible rows | PASS |
| T20 | Pause removes vacancy from public feed | PASS |
| T21 | Editor cannot reactivate; zero eligible rows, status remains on hold | PASS |
| T22 | Close removes vacancy; reactivation preserves first-publication date | PASS |
| T23a | Named publication without separate approval rejected | PASS |
| T23b | Separately approved public name and visible salary appear; internal client remains hidden | PASS |
| T23c | Changing public identity resets approval and blocks active publication | PASS |
| T24 | Audit contains all required lifecycle transitions, without UUID/timestamp ordering | PASS |
| T25a | Admin cannot update audit history; 42501 | PASS |
| T25b | Admin cannot delete audit history; 42501 | PASS |
| T25c | Admin cannot forge audit history; 42501 | PASS |
| T26 | Admin cannot delete vacancy; 42501 | PASS |
| T27 | Expired projection excluded from anonymous listing and slug lookup | PASS |
| A1 | Anonymous cannot execute role lookup; 42501 | PASS |
| A2 | Anonymous cannot directly read careers_jobs; 42501 | PASS |
| A3 | Anonymous cannot directly read careers_clients; 42501 | PASS |
| A4 | Anonymous cannot directly read careers_admin_users; 42501 | PASS |
| A5 | Anonymous cannot directly read careers_job_events; 42501 | PASS |
| A6 | Anonymous cannot directly read careers_public_positions; 42501 | PASS |
| A7 | Empty anonymous public feed remains callable | PASS |
| A8 | Anonymous cannot insert a job; 42501 | PASS |
| A9 | Anonymous cannot update jobs; 42501 | PASS |
| A10 | Anonymous cannot delete jobs; 42501 | PASS |
| O1 | Authenticated outsider role resolves to NULL | PASS |
| O2 | Outsider sees zero private jobs while fictional records exist | PASS |
| O3 | Outsider sees zero clients while fictional records exist | PASS |
| O4 | Outsider sees zero audit records while fictional records exist | PASS |
| O5 | Outsider sees zero role records while fictional records exist | PASS |
| O6 | Outsider cannot create job; expected authorized-role trigger error | PASS |
| O7 | Outsider cannot create client; 42501 RLS | PASS |
| O8 | Outsider cannot self-escalate; 42501 table permission | PASS |
| J1 | Empty JWT claims yield no role | PASS |
| J2 | Missing JWT sub yields no role | PASS |

Negative assertions check expected SQLSTATE and/or exact expected validation message. Authorization errors are not conflated with unrelated errors or missing required fields. Each permission-denial test has an independent handler. SQL tests use database role switching and claim settings; they do not constitute browser sign-in or HTTP bearer-token verification.

Expiry uses a privileged, transaction-only change to the **fictional projection's** expiration because transaction time does not advance. This verifies anonymous expiry filtering without touching real records or bypassing publication validation in application code.

## Cleanup and side effects

After rollback and Auth deletion, hosted counts were: temporary Auth identities **0**, Careers roles **0**, clients **0**, jobs **0**, events **0**, projections **0**. These were verified before creating Elias's real administrator identity. The only subsequently intentional persistent records are Elias's Auth identity and Admin role.

No real records were modified. No database objects, grants, RLS policies, Netlify settings or production deployment changed during the rehearsal. Fictional active vacancies were never committed and therefore were not publicly published.

Non-transactional side effects: Auth account creation/deletion itself, Auth/database logs, UUID randomness, resource usage and WAL activity may persist. No invitation or recovery email was requested for the fictional accounts; no external application URL was visited; no storage write or sequence-backed reference was used. Earlier trigger inspection found no Auth user lifecycle triggers or HTTP/email side-effect triggers.

The role-check repair retains its restricted owner, SECURITY DEFINER, pg_catalog search path and existing grants. Temporary migration membership was already verified revoked in the previous turn. The three previously reviewed function-access advisories remain intentional; anonymous execution is limited to the allowlisted feed, not private tables.

## Browser and delivery limitations

Private signed-in UI acceptance tests are **NOT EXECUTED**: `lovable auth-session --json --self` explicitly refuses session creation for this user-managed Supabase backend. No impersonation link, token or bypass was created. SQL rehearsal success is not claimed as authenticated browser verification.

Administrator password setup and email receipt remain owner actions. See `administrator-setup.md`. No deployment or SSR infrastructure change is included.

Latest public endpoint probe returned **HTTP 526** from the Supabase URL, with no CORS response header. Browser feed requests fail with `net::ERR_FAILED`; connected public listing/detail acceptance is therefore blocked by the external endpoint connection, not reported as passing. Database read tools still succeed. This does not establish whether the same failure occurs outside the sandbox.

Sign-in layout passed at 1440, 390 and 320px with no overflow. Recovery form switching and missing-link rejection passed, with zero uncaught browser errors. No recovery email was submitted. Nine focused TypeScript safeguards tests passed. The earlier local PostgreSQL proposal suite could not run because its isolated socket `/tmp/careers-sql` is absent; zero tests executed there, not a security-rule failure.
