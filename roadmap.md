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

- [x] Proposal revisions 1–2 written; revision 2 approved in principle by Elias (17 Dec 2026).
- [x] Proposal revision 3 with his second-round decisions (attachmentAV, Resend addresses, Cloudflare R2, schedule frequencies): docs/careers/candidate-applications-proposal.md.
- [x] Provider reviews and setup instructions: docs/careers/applications-infrastructure-review.md.
- [x] Proposal revision 4: malware protection revised for a PDF-only launch without a paid scanner (section 4; alternatives in the infrastructure review, A2).
- [x] Migration A revision 3 (15 tables, 13 functions; PDF only, clean verdict must name its check) drafted for review; tested only in the hosted-like isolated database (non-superuser, hosted default privileges): 32 new + 12 earlier tests pass; existing objects fingerprint-identical. Reproduce with tests/careers/bootstrap_local_db.sh.
- [x] Hosted read-only pre-flight done (nothing written).
- [x] Scheduler configuration drafted for separate approval: docs/careers/proposed-applications-migration-c-schedules.sql (untested; needs the functions).
- [x] Financial discipline rules recorded as a permanent project instruction; cost register at docs/infrastructure-cost-register.md. Proposal scope frozen (17 Dec 2026).
- [ ] Sequence set by Elias: 1 his final review of Migration A rev 4 SQL; 2 hosted rollback rehearsal; 3 his review of the results; 4 permanent migration; 5 application form; 6 application management portal; 7 CV inspection + ClamAV (Google Cloud deferred to this step, cost demonstration first); 8 email and backups; 9 privacy notice and legal review; 10 acceptance testing; 11 launch. Each step needs his approval.
- [x] Migration A revision 4: targeted corrections from Elias's independent review (dual checks, grant re-validation, least-privilege backend, complete history, controlled note erasure); 42 + 12 tests pass in the hosted-like database; summary in docs/careers/migration-a-rev4-review.md; later-phase requirements in docs/careers/applications-acceptance-requirements.md.
- [x] Execute Migration A — done 17 Dec 2026 under Elias's written authorization; all pre- and post-checks passed; USD 0. Report: docs/careers/migration-a-permanent-execution.md.
- [ ] Open decisions from Elias: Google Cloud region for the private ClamAV scanner (two-layer release decided 17 Dec 2026), Resend US processing and sender domain choice, R2 jurisdiction and optional table export, final bilingual privacy notice and legal review.
- [ ] External accounts only Elias can open: Google Cloud (private ClamAV scanner), Resend (+ DNS records at GoDaddy), Google Workspace mailboxes, Cloudflare R2 and Turnstile; Supabase Pro before launch. None opened.
- [ ] STOPPED after Migration A by Elias's instruction; every further step needs his explicit authorization. Next candidates: Migration B (application method on positions), buckets, functions, portal section, Migration C. None started.
- [ ] LAUNCH GATE: no real candidate data until privacy notice, malware protection, backup strategy and end-to-end security tests are approved; upgrade Supabase to Pro first.
- [x] Hosted rollback rehearsal of Migration A rev 4, run by Elias in the SQL Editor (17 Dec 2026): 58 groups, 54 pass, 3 partial (06, 20, 30), 1 not executed (39), 0 fail. Rollback verified read-only, four temporary Auth accounts deleted, post-check run (all as expected except one false caused by a sorting defect in the check itself; corrected query passes). Report: docs/careers/migration-a-hosted-rehearsal.md.
- [x] Permanent execution of Migration A rev 4 — executed 17 Dec 2026, 18:38 UTC; existing-object, record and administrator fingerprints unchanged; new-object fingerprint 968e0a88d8b8645b4bf763a97766eaf4; hosted rehearsal printed f25edc578a6b57c66bf88b9276d49892 — reconciled 17 Dec (CR+LF line endings in function text only, report section 10). Future fingerprints: normalise line endings; compare with the hosted rehearsal value, not a practice run. Conditions in section 7 of the report (unchanged SQL, fingerprint before, post-execution checks with `ORDER BY rolname` in the role check).
- [ ] Close on hosted, with fictional data, before the launch gate: tests 06, 20, 30, 39 (docs/careers/applications-acceptance-requirements.md, section D).
- [x] Migration A accepted by Elias (17 Dec 2026), fingerprint reconciliation accepted; Migration A is not to be modified for line endings.
- [x] Migration B revision 1 prepared as a proposal only: docs/careers/migration-b-proposal.md, proposed-applications-migration-b.sql, prepared rehearsal, read-only fingerprint and post-check. Local hosted-like result: 77 groups, 72 pass, 4 partial, 1 not executed, 0 fail. Nothing executed on hosted.
- [x] Migration B revision 1 accepted by Elias (17 Dec 2026): Native stays the default for new vacancies, External kept for existing ones, editor adjustment approved as part of the package, Native drafts allowed, Native publication and submissions stay off, external address field shown only for External.
- [x] Hosted rehearsal of Migration B prepared: hosted fingerprint re-read (31ee9763f50ef95cc8e39f4b793cd317, 586 lines, unchanged), four sign-in-blocked temporary accounts created (tests/careers/hosted_b/TEMP_ACCOUNTS_TO_DELETE.txt), final file docs/careers/migration-b-hosted-rehearsal.sql (SHA-256 f9af22e9ddca14b95ede09dd0c1031b7978d904a8c003b0601fbc14a98ce7f73, LF endings). Group count corrected to 77.
- [x] Migration B hosted rehearsal run by Elias (17 Dec 2026): 77 groups, 72 pass, 4 partial (06, 20, 30, B17), 1 not executed (39), 0 fail. Rollback verified with migration-b-postcheck.sql (fingerprint 31ee9763… 586 lines unchanged), four temporary accounts deleted, public feed HTTP 200. Definitive post-migration fingerprint for the permanent run: 797c01db22ed77be5be29cf5815090b2 (590 lines). Vacancy record baseline d298c7094a4ea8024297754a52a64c36.
- [x] Permanent Migration B revision 1 executed 17 Dec 2026 (fingerprint 797c01db22ed77be5be29cf5815090b2, 590 lines, equal to the hosted rehearsal); vacancy editor adjustment done and accepted with fictional data, all removed. See docs/careers/migration-b-proposal.md section 11.
- [ ] STOPPED after the Migration B package by Elias's instruction. Native applications stay off; nothing deployed to Netlify. Next package needs his explicit authorization. Open: acceptance requirements A–E incl. 06, 20, 30, 39, B17.

- [x] Implementation Package 2 (native candidate experience, frontend only), 17 Dec 2026: /careers/:slug/apply shows only unavailable states (closed, external, not available); /careers/privacy shows no notice until the approved text arrives; the bilingual form, CV picker, consents and confirmation exist as components and are reachable only on the development server at /dev/application-preview with fictional vacancies (left out of published builds). Rules in src/lib/careers/application.ts, wording in application-copy.ts, tests in tests/careers/application.test.ts. Hosted database untouched (fingerprint 797c01db… 590 lines).
- [x] (superseded by Package 3) STOPPED after Package 2 by Elias's instruction. Next packages (server integration, Recruiter Experience) need his authorization. Waiting on him: approved bilingual Privacy Notice, careers@sync-talent.io mailbox. Carried forward: 06, 20, 30, 39, B17, security advisor notes, External publication browser workflow, production response of /dev/application-preview (only the build contents were checked).

- [x] Implementation Package 3 (Recruiter Experience, frontend only), 17 Dec 2026: /admin/applications (Table default + Kanban, counters, search, filters, pagination) and /admin/applications/:id (profile, CV metadata, notes, activity, consent, related applications); shared status control with Admin-only terminal stages and conflict detection; no CV access. Rules in src/lib/careers/recruiter.ts, data access in recruiter-data.ts, screens in src/components/careers/recruiter/. Isolated database test tests/careers/recruiter/run.sh (19 pass); fictional preview at /dev/recruiter-preview (development server only). Three Package 2 refinements applied. Hosted database untouched (797c01db… 590 lines). Results: docs/careers/applications-acceptance-requirements.md section G.
- [ ] STOPPED after Package 3 by Elias's instruction; Package 4 (secure CV downloads) not authorized. Open: signed-in acceptance on the hosted portal (needs his session or authorized temporary accounts), production response of /dev/* routes (blocker), limitations L1–L7, plus everything carried forward (06, 20, 30, 39, B17, advisor findings, External publication workflow, screen-reader testing, analytics protection). Waiting on him: approved bilingual Privacy Notice, careers@sync-talent.io, confirmation of three extra Spanish terms (Por contrato, Temporal, Prácticas profesionales).
