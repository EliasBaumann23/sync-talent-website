# Candidate applications: backup and recovery

Status 21 Dec 2026: built and tested locally against a stand-in store. No account exists, nothing is stored anywhere.

## 1. What is backed up

| Item | Where in the store | When | Kept |
| --- | --- | --- | --- |
| Each released CV, AES-256-GCM, checksum-verified after writing | `cv/<document id>` | daily, new documents only | as long as the CV legitimately exists; removed at erasure |
| Inventory: document ids, checksums, the complete erasure ledger (identifiers only) | `inventory/<date>` | daily | 35 days |
| **Database export**: all 15 Careers tables with recruitment data, compressed, AES-256-GCM, read back and compared before it counts | `db/<date>` | daily | 35 days |

Encryption happens inside the Supabase function; the store never sees the key. The name of each object is part of what
is authenticated, so a copy cannot be passed off as another document or another day. Not exported: rate-limit counters,
upload attempts, download authorizations, the public list (derived) and the run register.

## 2. Checks

| Check | When | Failure is recorded as |
| --- | --- | --- |
| Every CV copy read back, decrypted, compared with the recorded checksum; damaged or missing copies re-queued | weekly | failed run, `backup_copy_invalid` |
| Copies nothing accounts for are removed | weekly | `backup_copy_removed` |
| Newest export exists (not older than two days), opens with the key, is complete and internally consistent | weekly | `export_missing`, `export_invalid` |
| Export consistency: all tables present, counts match, no orphaned rows, every anonymized application has a ledger entry, no personal field, no live document | daily and weekly | `export_inconsistent` |
| Erasure ledger against the live records: everything the ledger says is erased is anonymized, its documents deleted, its backup copy removed | weekly | `erasure_ledger_inconsistent` |

## 3. Erased people cannot come back
- A CV copy is removed in the same procedure as the CV. If the store cannot be reached, the erasure does not proceed.
- Restoring a single CV is refused for a deleted document and for an anonymized application, checked again immediately before and after writing.
- A dated export can hold a person erased after it was taken. It is never loaded as it is: `scripts/careers/backup-tool.ts scrub`
  applies the **current** ledger (from the live database, or from the newest inventory if the database is lost) and refuses
  to write a result that fails the consistency checks. Applying it twice changes nothing.
- Dated items expire after 35 days.

## 4. Recovery

| Loss | Procedure | Tested |
| --- | --- | --- |
| One CV file lost or damaged in storage | housekeeping task `backup_restore` with the document id | locally (E07) |
| Database damaged or lost | 1. new empty project with all migrations; 2. `backup-tool open` the chosen export; 3. `backup-tool scrub` with the current ledger (mandatory); 4. `backup-tool check`; 5. load the tables in dependency order as the migration owner; 6. restore CV files for live documents only; 7. counts and checksums; 8. only then open to staff | steps 2 to 4 locally (E12); **steps 5 to 8 never executed** |

Recovery objectives (proposed, not yet demonstrated): data loss at most 24 hours (one daily run), 48 hours if a run
fails once; recovery time one working day for a single file within minutes, and one to two working days for the database.

## 5. Limitations
- Step 5 (loading an export into a new project) is a manual, privileged procedure and has not been rehearsed. It must be drilled once before launch.
- The export is one object held in the function's memory: it stops with "export too large" above 100,000 rows per table or 64 MB. Far above the expected volume; a larger system needs a streamed export.
- Supabase's own backups do not exist on the Free plan and never include stored files. Until a paid plan is approved, the export in section 1 is the only database copy.
- Sign-in accounts (`auth.users`) are not in the export: staff accounts are re-created by hand after a total loss.
- The key exists in the function settings and in one offline copy held by Elias. Without the key no backup can be read by anyone.
- The 35 days are enforced by the daily run. An expiry rule in the store (section 6 of `email-and-backup-accounts.md`) is recommended as a second guarantee.

## 6. Deviations from the design agreed on 12 Dec 2026 (`applications-infrastructure-review.md`, section B)

| Agreed | Built | Reason |
| --- | --- | --- |
| Folder `manifest/` | `inventory/` | name only |
| Database export "optional" | included, daily | required by the Package 5 finalization brief |
| 35-day expiry by the store's own rule | by the daily run, store rule recommended in addition | works without relying on a dashboard setting; both together are stronger |
| Database covered by Supabase Pro backups | not available (Free plan, Pro unapproved) | cost decision still open |
| Recovery drill before launch | steps 2 to 4 automated and tested; full drill outstanding | needs the real store and a second project |
