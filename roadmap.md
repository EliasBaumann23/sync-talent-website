# Careers and private job management

- [x] Inspect connection status and evaluate Netlify-compatible dynamic SEO options without changing hosting.
- [x] Connect the user's external Supabase project.
- [x] Confirm administrator profiles: no additional profiles; keep permissions in a separate role table.
- [x] Strengthen proposed SQL: controlled function owners, confidential public projection, Admin-only sensitive approvals, append-only audit events, salary validation and lifecycle; 12 isolated PostgreSQL tests passed.
- [x] Obtain explicit approval for the revised proposal; approved November 12, 2026.
- [x] Apply Careers-only schema, role policies, public projection, expiry checks and audit events; hosted anonymous feed returns 200 and all five underlying tables deny anonymous access.
- [x] Run corrected transactional hosted rehearsal and verify rollback: 9 anonymous-boundary tests passed; Admin and 4 outsider tests failed with the known auth-schema permission defect; 23 dependent tests explicitly not executed. Results in docs/careers/hosted-rehearsal-results.md.
- [x] Apply approved role-check repair with unchanged ownership/grants and revoked temporary membership.
- [x] Run complete corrected hosted rehearsal: 56 individual assertions PASS, none FAIL or NOT EXECUTED; verify rollback and delete both temporary Auth accounts.
- [x] Prepare Elias's Supabase Auth identity and protected Admin role without a password or email delivery.
- [x] Implement administrator login, reset, client management, job editing, private preview and publication lifecycle; align client approvals with the database's separate-save rule.
- [x] Implement browser-fetched Careers listing, filters, detail pages, approved external application links and public navigation integration.
- [x] Verify public lifecycle changes without redeployment, confidentiality and authorization in rolled-back connected database tests.
- [ ] Verify signed-in browser workflows — blocked: no test session can be created for this user-managed Supabase backend; Elias performs the private acceptance checklist in docs/careers/administrator-setup.md.
- [x] Verify connected public browser listing/detail: live lifecycle test with one labelled temporary vacancy passed and the record was deleted.
- [ ] Dynamic job SSR/sitemap — intentionally deferred pending approval; Netlify settings and production remain unchanged.

## Functional acceptance completion

- [x] Recheck HTTP 526: not reproducible; health and public feed return 200 over verified TLS; app configuration correct, nothing changed.
- [x] Finish role-aware status actions, audit history, public error states and 15-second live refresh.
- [x] Public browser acceptance passed (empty, error/retry, filters, detail, JobPosting, publish/edit/pause/reactivate/close without reload, 1440/390/320).
- [x] Administrator activation instructions, preview links and readiness report written; nothing deployed.

## Native candidate applications

- [x] Proposal written; architecture approved by Elias with conditions (17 Dec 2026): Supabase functions, Free for development and Pro before launch, logged CV downloads for Admin and Editor, Turnstile, custom limits, Resend, retention 12/24 months.
- [x] Proposal revised to revision 2 (limits, quarantine and scanning, email queue, identity matching, backup and recovery, Atlas Talent readiness, costs, test plan): docs/careers/candidate-applications-proposal.md.
- [x] Migration A drafted (docs/careers/proposed-applications-migration-a.sql) and tested only in an isolated local database: 26 new tests + 12 earlier tests pass; existing Careers objects fingerprint-identical before and after. Reproduce with tests/careers/bootstrap_local_db.sh.
- [ ] Execute Migration A — waits for Elias's explicit approval of the SQL. Then run a transactional hosted rehearsal.
- [ ] Open decisions from Elias: scanner (after checking its data-processing terms), US processing by Resend, team notification address, backup storage provider, schedule frequency, final bilingual privacy notice and legal review.
- [ ] After Migration A: Migration B (application method on positions), buckets, functions, portal section, Migration C (schedules). None started.
- [ ] LAUNCH GATE: no real candidate data until privacy notice, malware protection, backup strategy and end-to-end security tests are approved; upgrade Supabase to Pro first.
