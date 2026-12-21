# Candidate applications: backup and recovery

Status 21 Dec 2026 (revised after the Package 5 final review): built and tested locally against a stand-in store.
The R2 bucket exists (owner-side); the functions that use it are not deployed. Nothing is stored there yet.

## 1. What is in the backup store

| Item | Name in the store | Written | Kept |
| --- | --- | --- | --- |
| Each released CV, AES-256-GCM, checksum-verified after writing | `cv/<document id>` | daily, new documents only | as long as the CV legitimately exists; removed at erasure |
| **Erasure record**: identifiers, scope, reason, time; encrypted | `erasure/a/<application id>`, `erasure/c/<person id>` | **before** each erasure changes anything | permanently (no personal data; must outlive every export) |
| **Database export**: 16 Careers tables from one database snapshot, compressed, encrypted, read back and compared | `db/<date>` | daily | 35 days (store rule: 36) |
| Inventory from the same snapshot: document ids, checksums, the erasure ledger | `inventory/<date>` | daily | 35 days (store rule: 36) |

Encryption happens inside the Supabase function; the store never sees the key. The name of each object is part of
what is authenticated, so an object cannot be passed off under another name or date. Not exported: rate-limit
counters, upload attempts, download authorizations and the run register.

**Store rules:** lifecycle deletion applies to `db/` and `inventory/` only. `cv/` and `erasure/` must have no rule.

## 2. One snapshot (Migration F)

`careers_export_snapshot()` returns every exported table from a single SQL statement, so an application with its
document, consents and history, and every erasure, is either completely in an export or not at all. There is no
table-by-table fallback. Tested under concurrent submissions, releases, consent changes and erasures (E13).

## 3. Checks

| Check | When | Recorded as |
| --- | --- | --- |
| Every CV copy read back, decrypted, compared; damaged or missing copies re-queued; unaccounted copies removed | weekly | `backup_copy_invalid`, `backup_copy_removed` |
| Newest export exists (not older than two days), opens, is complete and consistent | weekly | `export_missing`, `export_invalid` |
| Export consistency: tables, counts, links, every anonymized application has a ledger entry, no personal field, no live document | daily, weekly | `export_inconsistent` |
| Every erasure in the database has its record in the store; a missing one is rewritten | weekly | `erasure_record_missing` |
| Erasure ledger against the live records | weekly | `erasure_ledger_inconsistent` |

## 4. Erased people cannot come back

1. The erasure record is written to the store and read back before anything changes. If the store does not confirm
   it, the erasure is refused and nothing has changed; it is repeated when the store answers.
2. Files leave both buckets and are confirmed gone; the CV copy is removed from the store.
3. The application, then the person, are anonymized.
4. A recovery reads **all** erasure records from the store and applies them to the export before anything is loaded.
   If completeness cannot be shown, the tool writes no ledger and the recovery stops.
5. Restoring a single CV is refused for a deleted document and for an anonymized application.

A record can exist for an erasure that was interrupted. A recovery then anonymizes that application too: its erasure
had been ordered.

## 5. Recovery objectives

| | Value | Basis |
| --- | --- | --- |
| Data loss (RPO), applications | up to 24 hours; 48 if one daily run fails | one export a day |
| Data loss, erasures | none | recorded in the store before they happen |
| Recovery time (RTO), one CV | minutes | task `backup_restore`, tested locally |
| Recovery time, database | one to two working days | drill executed locally only (E16); hosted drill outstanding |

Lost in a total loss: applications received after the last export, CVs still in quarantine, uploads in progress.

## 6. Database recovery drill (isolated environment)

Executed locally end to end (test E16: second empty database, total loss of records and files). On hosted it needs
a separate, empty Supabase project and is NOT EXECUTED. Order, with the tool `scripts/careers/backup-tool.ts`
(key and read-only R2 settings in the environment, never on the command line):

| # | Step | Stops when |
| --- | --- | --- |
| 1 | Build the empty project from all migrations (incl. D, E, F); native applications stay off; functions not yet deployed | |
| 2 | `list db/`, `fetch`, `open`, `check` the newest export | wrong key, damaged, inconsistent |
| 3 | `ledger export.json ledger.json` | the erasure records are not provably complete |
| 4 | `scrub export.json ledger.json clean.json` | ledger not complete, not for this export, result inconsistent |
| 5 | `sql clean.json load.sql enable-access.sql` | export not scrubbed |
| 6 | Recreate the staff sign-in identities with their original ids | |
| 7 | Execute `load.sql` as the migration role: one transaction, checks itself, leaves **no staff member active and the public list empty** | database not empty, missing identities, any broken link, any erased person not anonymized |
| 8 | Deploy the functions with the backup settings; restore each live CV with `backup_restore` (refuses erased documents, verifies the checksum) | copy missing or damaged |
| 9 | Verify: storage reconciliation, erasure ledger check, one backup run (settles copies of documents erased after the export) | any difference |
| 10 | Only now execute `enable-access.sql`: staff access for the people who had it, public list restored | |

Unverified on hosted (see `package-5-review-corrections.md`, section 4): whether the migration role may suspend the
record rules for the load transaction, and recreating identities with their original ids.

## 7. Limitations

- The export is one object in the function's memory: it stops with "export too large" above 100,000 rows or 64 MB.
- Supabase's own backups do not exist on the Free plan and never include stored files. This export is the only database copy.
- Sign-in accounts are not in the export.
- The key exists in the function settings and in the copy Elias holds. Without it no backup can be read by anyone.
- If the backup store is unreachable, erasures wait.
- If the store loses a confirmed erasure record for an erasure made after the last export, and the database is lost before the weekly check, the loss is undetectable.

## 8. Deviations from the design agreed on 12 Dec 2026 (`applications-infrastructure-review.md`, section B)

| Agreed | Built | Reason |
| --- | --- | --- |
| Folder `manifest/` | `inventory/` | name only |
| Database export "optional" | included, daily, from one snapshot | Package 5 finalization and final review |
| 35-day expiry by the store's rule | by the daily run, plus the store's 36-day rule | two independent guarantees |
| Erasure ledger inside the daily inventory | separate records written at erasure time | review finding C |
| Erasure proceeds when the store is down | erasure waits | review finding C: the record must exist first |
| Database covered by Supabase Pro backups | not available (Free plan) | cost decision open |
| Recovery drill before launch | local drill complete; hosted drill outstanding | needs a second project |
