# Corrected hosted rehearsal results

The transactional rehearsal reached `END_OF_REHEARSAL_REACHED` and intentionally raised `P0001: REHEARSAL_RESULT`. That exception rolled back the entire statement; it is the expected cancellation mechanism, not a transport or unexpected SQL failure. The security review did **not** pass overall.

## Executed tests

| Test | Result | Evidence |
|---|---|---|
| Admin creates client | FAIL — blocking defect | `42501: permission denied for schema auth` in `careers_role()` |
| Outsider reads private jobs | FAIL — authorization evaluation broken | Same schema-auth error, not expected denial |
| Outsider reads private clients | FAIL — authorization evaluation broken | Same schema-auth error, not expected denial |
| Outsider reads audit records | FAIL — authorization evaluation broken | Same schema-auth error, not expected denial |
| Outsider cannot create jobs | FAIL — wrong error | Same schema-auth error, not the required authorization violation |
| Anonymous role has no inherited admin identity | PASS | `current_user = anon`, `auth.uid() IS NULL`, JWT `sub` absent |
| Anonymous cannot read careers_jobs | PASS | Expected `42501`, exact table permission denial |
| Anonymous cannot read careers_clients | PASS | Expected `42501`, exact table permission denial |
| Anonymous cannot read careers_admin_users | PASS | Expected `42501`, exact table permission denial |
| Anonymous cannot read careers_job_events | PASS | Expected `42501`, exact table permission denial |
| Anonymous cannot read careers_public_positions | PASS | Expected `42501`, exact table permission denial |
| Anonymous cannot call careers_role | PASS | Expected `42501`, function permission denial |
| Anonymous cannot insert jobs | PASS | Expected `42501`, table permission denial |
| Anonymous public feed is callable | PASS | Array response, empty because no active vacancy could be created |

## Not executed — blocked by the Admin setup failure

Each of these remains unverified, not passed:

- T02: Admin creates draft.
- T03: Draft hidden from anonymous feed.
- T04: Admin publishes.
- T05: Anonymous role retrieves an active fictional vacancy.
- T06: Active anonymous response redacts client identity.
- T07: Active anonymous response hides numerical salary bounds, currency, period and notes.
- T08: Paused vacancy hidden.
- T09: Reactivation shows edited content.
- T10: Closed vacancy hidden.
- T11: First publication date preserved.
- T12: Confidential client name blocks publication.
- T13: Audit history matches expected event multiplicities without timestamp/UUID ordering assumptions.
- T14: Audit update denied.
- T15: Audit delete denied.
- T16: Audit insert denied.
- T17: Past expiration blocks publication.
- T18: Expired vacancy excluded from anonymous feed.
- T19: Editor creates confidential draft.
- T20: Editor cannot publish.
- T21: Editor cannot reactivate a closed vacancy.
- T22: Editor cannot create named-client job.
- T23: Editor cannot change sensitive settings.
- T24: Editor cannot self-escalate.

The T23 acceptance condition in the submitted, unexecuted branch also permits a missing salary-range error; that must be narrowed to the expected sensitive-permission error before a future rerun. It is not counted as a pass here. All negative permission checks have individual exception handlers; the broken Admin prerequisite deliberately skips dependent cases instead of fabricating results.

## Rollback and side effects

Before and after counts are identical: zero Auth users, roles, clients, jobs, audit events and public projections. No fictional records remain, and there were no real records to modify in these tables. No migration, Netlify change, website change or deployment was performed for this rehearsal.

Inspected non-system triggers on the affected tables: only timestamp, job validation, projection synchronization and audit triggers; no custom trigger on `auth.users`. Their reviewed bodies contain database work only, not email, HTTP, storage or scheduled calls. Random UUID generation consumes randomness; execution may leave operational/query logs and database resource/WAL activity. Those are not rolled back. No sequence-backed reference was consumed by this design.

## Blocking defect

`sync_careers_role_reader` lacks effective `USAGE` on the reserved `auth` schema, so its `auth.uid()` call fails. Public feed boundaries remain restricted, but authenticated staff checks do not work. The previously proposed role-check repair has not been applied. Any schema/function repair requires separate approval; this rehearsal preserved the existing architecture.