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
- [ ] Verify signed-in browser workflows — blocked: preview session service does not support this user-managed Supabase backend; account owner must finish password setup and perform the private UI acceptance checks.
- [ ] Verify connected public browser listing/detail — blocked: latest Supabase endpoint probe returns HTTP 526 and browser requests fail; database-tool security tests still pass.
- [ ] Configure and verify owner password recovery delivery — blocked: requires Supabase email/redirect configuration and receipt by Elias; no configuration changed or email sent.
- [ ] Dynamic job SSR/sitemap — intentionally deferred pending approval; Netlify settings and production remain unchanged.
## Functional acceptance completion

- [ ] Recheck HTTP 526, SSL and frontend configuration; report exact endpoints and manual settings.
- [ ] Finish role-aware status actions, audit history, public error states and live refresh.
- [ ] Verify public/private browser workflows where authorized sessions are available and clean temporary records.
- [ ] Provide administrator activation instructions, preview links and readiness report; do not deploy.
