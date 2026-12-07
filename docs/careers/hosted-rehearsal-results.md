# Hosted rehearsal results — after role-check repair

Repair migration applied atomically: `careers_role()` body and `careers_own_role` policy now use the exact installed `auth.uid()` claim logic. Owner `sync_careers_role_reader`, SECURITY DEFINER, `search_path=pg_catalog` and EXECUTE grants (owner, authenticated, service_role) unchanged. Temporary membership revoked; only the pre-existing admin-option membership (no SET/INHERIT) remains.

Rehearsal ended with intentional `P0001 REHEARSAL_RESULT` after `END_OF_REHEARSAL_REACHED` (full rollback).

| Test | Result |
|---|---|
| O1 Outsider role resolves to NULL (no schema-auth error) | PASS |
| O2–O5 Outsider sees 0 jobs, clients, events, roles | PASS |
| O6 Outsider cannot create job | PASS — blocked by trigger "Authorized Careers role required" |
| O7 Outsider cannot create client | PASS — 42501 RLS |
| O8 Outsider cannot self-escalate | PASS — 42501 |
| A1 Anonymous cannot call careers_role | PASS — 42501 |
| A2–A6 Anonymous denied on all five tables | PASS |
| A7 Anonymous public feed callable | PASS |

NOT EXECUTED: T01–T24 Admin/Editor lifecycle, confidentiality, salary redaction, audit and expiry tests — they require fictional Auth identities (see chat decision).
