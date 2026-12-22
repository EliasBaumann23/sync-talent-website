# Package 6: final acceptance report and launch readiness review (22 Dec 2026, UTC)

Evidence classes: **V** verified by Lovable on the hosted project; **O** reported by Elias (operator); **L** local
simulation only; **NV** not verified. Nothing in this review changed the hosted project.

## 1. Package 6 results, consolidated

| Stage | Result | Class |
| --- | --- | --- |
| Hosted run 2 (by hand, four applications) | 29 passed, 1 failed (M01), 8 not executed | V |
| Remediation deployed (ZIP `3d52a2b5…518b`, 53 files, 4 functions) | deployed, source comparison passed | O |
| Isolated recovery drill against R2 | 21 of 21; 104 rows, 16 tables; erased applications stay anonymized | O |
| Targeted hosted acceptance (19:19 to 19:26) | 19 passed, 0 failed, 0 not executed | V |
| Restore answers | Z restored, X refused, Y refused, HTTP 200 each | O; effect on stored files V (T07, T08) |
| Operator loop | 7 backup runs, 21 answers configured, 0 not configured, 0 non-200; last export 179 rows | O; 24 runs, 0 failed in the register V |
| Shutdown | secret file removed, production Scheduler PAUSED, no temporary jobs | O |

Position of the nine run-2 checks that did not pass:

| Check | Status now | Basis |
| --- | --- | --- |
| M01 maintenance | superseded, passed | T11 (V) |
| K01 encrypted backup | superseded, passed | T05, T06 (V) |
| S03 antivirus verdict | superseded, passed | T04 (V) |
| M02 email | partly superseded | T12: accepted by the provider (V). Delivery events: NV, the sending-only key may not read them (`not_permitted`), by decision. Inbox receipt: team notifications O; candidate confirmations go to provider test addresses |
| A03 antivirus file through the form | NOT EXECUTED, accepted | workstation antivirus blocked the file; server-side detection verified (T04) |
| S04, S05, S06 | NOT EXECUTED on hosted, accepted | L only (hosted timing; scanner identity) |
| R01 retention expiry | NOT EXECUTED on hosted, accepted | L only (needs months to pass) |

Further limitations: the emergency erasure during a backup outage (notice email, automatic completion) is L only;
the function fingerprint was not re-run after 22 Dec 03:40 (no schema migration since); Google Cloud cost not read
from an invoice.

**Remediation phase: acceptance criteria met.** Backup fails closed and is configured, CV copies are made, removed on
erasure and restorable, erasure records are complete (0 pending), hosted antivirus detects, maintenance processes
run. Closed, with the limitations above.

Hosted state (V, 19:30): applications off, 0 active vacancies, 0 real native vacancies, 1 account, 0 un-erased
applications, 0 live documents, 0 stored files, both buckets private (PDF only, 10 MB), 16 ledger entries, 0 failed
runs since 17:38.

## 2. Database advisor findings (7)

| # | Finding | Actual risk | Mitigation in place (V) | Remediation | Blocks launch |
| --- | --- | --- | --- | --- | --- |
| 1 | `careers_apply_limits`: access rules on, none defined | none: this means nobody but the backend can read or write | no grant to anonymous or signed-in users | none; intended | no |
| 2 | `careers_upload_intents`: same | none | same | none; intended | no |
| 3 | `careers_public_jobs` callable without sign-in | low: it is the public vacancy feed by design | allowlisted fields only; owner cannot log in, is not superuser, cannot bypass access rules; fixed search path | none; intended | no |
| 4 | `careers_public_jobs` callable by signed-in users | same as 3 | same | none | no |
| 5 | `careers_role` callable by signed-in users | low: returns only the caller's own active role, takes no input | restricted owner, fixed search path | none | no |
| 6 | `careers_use_download_grant` callable by signed-in users | low: consumes a single-use grant only if it belongs to the caller; 32+ character token stored hashed; one answer for every refusal | grant creation stays in `careers-staff` behind the staff check | none | no |
| 7 | Leaked-password protection off | medium: staff accounts guard candidate data; a reused password would not be refused | 1 account; no second factor registered (0) | switch on in the sign-in settings (plan-dependent, NV) and/or add a second factor for staff | yes, as part of item B below |

Also read: 9 performance notes (7 foreign keys without an index, others) — no effect at launch volume, not blocking.
The basic security scan reports only finding 7.

## 3. Other findings of this review

- **A. No real Privacy Notice is recorded.** The only notice records are the fictional `ACCEPTANCE-TEST-1` (en, es).
  A real application would be recorded against a fictional notice. Blocking.
- **B. Staff account protection.** Finding 7, no second factor, and whether public sign-up is switched off is NV.
- **C. Site dependencies.** The dependency scan lists known vulnerabilities in the site's packages (2 critical, many
  high and moderate; mostly indirect, via the MCP, TanStack and Tailwind packages; `zod` and `seroval` direct). The
  Edge Functions and the scanner container are not covered by this scan. Update before the frontend is published.
- **D. Supabase plan.** Free pauses after about a week without activity and has no daily database backup (cost
  register). The own encrypted daily export to R2 covers the backup gap (drill 21/21); the pause risk remains.
- **E. Team mailbox.** Team notifications arrived (O). The emergency erasure depends on that mailbox keeping mail.

## 4. Completion plan, by priority

Blocking before real candidate data:
1. Real Privacy Notice (en, es) published and recorded with its checksum and date — needs Elias's text. (A)
2. Staff accounts: leaked-password check and/or second factor; confirm public sign-up is off; second Admin or a
   documented recovery of the only Admin account. (B, finding 7)
3. Supabase plan decision with the nine-point justification already in the cost register. (D)
4. Site dependency updates, then build and tests. (C)
5. Frontend publication plan and the controlled activation checklist (applications switch, first real native vacancy,
   production Scheduler), each step with its rollback; fingerprint re-run immediately before activation.
6. Operational handbook: daily checks, failed run, backup outage and emergency erasure, recovery, erasure requests.

Not blocking, recorded:
7. Email delivery evidence (provider dashboard, by Elias) without widening the key.
8. Google Cloud and R2 cost read from the first invoices.
9. Index the 7 foreign keys when volume grows.
10. Known code alignment notes (notice selection, clean-up horizon, native vacancy metadata).

No production launch, Scheduler activation, publication or real data without Elias's authorization.
