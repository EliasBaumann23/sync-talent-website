# Migration E: fictional acceptance-test vacancies are never public

Status 21 Dec 2026: developed and tested locally. **Not executed on hosted; needs Elias's authorization** (rehearsal first).

| File | Purpose | SHA-256 |
| --- | --- | --- |
| `proposed-applications-migration-e.sql` | the migration, one transaction | `0c61772da2121e832d1a3be1b4cda14a7e1920625839430dc314f8e5ab718a34` |
| `migration-e-hosted-rehearsal.sql` | rollback rehearsal for hosted (never commits) | `95dc2efdd11869650f1a0bdb0bb2a8c98f8a6711cc18f52d8140d41c01081ce2` |
| `migration-e-postcheck.sql` | read-only check after the rehearsal and after a permanent run | `5acac60444fef8c591a67de0181772b413ee050014369d92d689aaaf8180d17f` |

## 1. Why
The hosted acceptance run needs a vacancy that accepts applications. Every active vacancy is copied to the public list,
which feeds the Careers page, the vacancy page, the sitemap and the structured data. A fictional vacancy must never be there.

## 2. What changes (three objects, nothing else)
1. `careers_public_positions` gets a CHECK constraint: a row whose address starts with `acceptance-test-` cannot exist.
2. `careers_sync_public_and_audit()` gets one added condition: such a vacancy is not copied, whatever its status. Owner,
   SECURITY DEFINER, search path, permissions and the history entry are unchanged.
3. New trigger `careers_guard_acceptance_job` on `careers_jobs`: the marker cannot be added or removed later, only an
   Admin (or the backend) can create such a vacancy, and it is always native, confidential and without a client.

No grant, no policy, no new role, no change to applications, candidates, documents, storage or the native switch.

## 3. How the requirements are met

| Requirement | Enforced by |
| --- | --- |
| Never in public listings, search, direct detail, sitemap, indexing | database (1, 2): all of these read the public list only |
| No applications from unauthorized visitors | `careers-apply`: for such a vacancy every step (context, start, finalize) needs the session of an active Admin, verified with the sign-in service and the staff register each time; everyone else gets the answer of a vacancy that does not exist. Origin, limits, Turnstile, vacancy state and document rules still apply. The database accepts application writes from the backend only (existing rule, test E08) |
| Narrow, authenticated mechanism | Admin page `/admin/acceptance/<slug>` (the real form); no parameter, header or setting opens it for anyone else |
| Identifiable for staff | label in Positions, Applications (list, cards, filter) and the application page |
| Excluded from metrics | status counters of Positions and Applications leave them out |
| No general bypass | the marker only **removes** publication; it relaxes no rule. The native switch still decides whether any vacancy can be active |

The fictional notice `ACCEPTANCE-TEST-1` is refused by `careers-apply` for every real vacancy and is dated 1 Jan 2000, so any real notice takes precedence.

## 4. Tests

| Test | Result |
| --- | --- |
| Rehearsal locally, hosted-like database, LF and CR+LF | 10 groups: 9 full, E07 partial (Editor/Admin needs a sign-in identity), 0 failed; baseline restored; identical both ways |
| Permanent run locally | fingerprint equals the rehearsal's "after" value; second run refused |
| Editor refused / Admin allowed / marker permanence with real sessions | recruiter suite P3: pass |
| Admin-only gate on every step, fictional notice refused for real vacancies | backend suite E11: pass |
| Regression: backend 49/49 + 12/12, recruiter 22/22 | pass, with Migration E installed |
| Complete acceptance sequence on the local simulation | 28 passed, 0 failed, 3 not executed |

Not verified: behaviour on hosted (owner of the publication function, temporary role membership, fingerprint). The
rehearsal exists for exactly that. Local fingerprints differ from hosted by design (default privileges); only the hosted
rehearsal's own value is compared with a permanent run.

## 5. Order on hosted (each step needs authorization)
1. `migration-b-fingerprint.sql`: expect `242648e52e02b89fd707110a4f488023 (609 lines)`.
2. `migration-e-hosted-rehearsal.sql`: expect `REHEARSAL_RESULT` with E07 partial only; note the "AFTER MIGRATION E" value (612 lines expected).
3. `migration-e-postcheck.sql`: every "expected" value.
4. Permanent run, then post-check with the `[E]` values and the fingerprint equal to step 2.

Rollback after a permanent run: drop the trigger and its function, drop the constraint, and re-create the publication
function with its Migration A text (kept in `supabase/migrations/20261112164324_*.sql`, lines 199-216). Only possible while no `acceptance-test-` vacancy is active.
