// Erasure of one application (data request, consent withdrawal, manual decision or expired retention).
// Order, each step safe to repeat: (1) the files are marked deleted, which at once blocks release and download;
// (2) the stored objects are removed from BOTH buckets and their absence is confirmed; (3) the backup copy is removed,
// or left marked for the backup run; (4) the erasure is recorded in the ledger; (5) the application is anonymized, and
// the database itself empties every personal field, note, file name and link in the same statement; (6) queued emails
// are stopped; (7) the candidate record is anonymized once no other application describes that person.
// The database refuses step 5 unless steps 1 and 4 happened, so no path can anonymize around the file deletion.
import type { Db, FileStore, Log } from './ports.ts';

export type EraseReason = 'retention' | 'data_request' | 'consent_withdrawal' | 'manual';
export interface BackupCopies { remove(documentId: string): Promise<void> }
export interface EraseDeps { db: Db; store: FileStore; quarantineBucket: string; releasedBucket: string; backup: BackupCopies | null; log: Log; nowMs(): number }
export type CandidateOutcome = 'anonymized' | 'already' | 'kept' | 'held' | 'none';
export type EraseResult =
  | { ok: true; application: 'anonymized' | 'already'; candidate: CandidateOutcome; documents: number; backup_pending: number }
  | { ok: false; code: 'unknown' | 'files_remaining' | 'refused' };

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const iso = (ms: number) => new Date(ms).toISOString();
interface Doc { id: string; storage_path: string; deleted_at: string | null; backed_up_at: string | null; backup_removed_at: string | null }

export async function eraseApplication(d: EraseDeps, applicationId: string, reason: EraseReason, erasedBy: string | null): Promise<EraseResult> {
  if (!UUID.test(applicationId)) return { ok: false, code: 'unknown' };
  const app = (await d.db.select<{ id: string; candidate_id: string | null; anonymized_at: string | null }>('careers_applications', `select=id,candidate_id,anonymized_at&id=eq.${applicationId}`))[0];
  if (!app) return { ok: false, code: 'unknown' };
  const docs = await d.db.select<Doc>('careers_application_documents', `select=id,storage_path,deleted_at,backed_up_at,backup_removed_at&application_id=eq.${app.id}`);
  // 1. Mark first: from this moment the database refuses a release, a download grant and the use of an issued grant.
  for (const doc of docs) if (!doc.deleted_at) await d.db.update('careers_application_documents', `id=eq.${doc.id}&deleted_at=is.null`, { deleted_at: iso(d.nowMs()), scan_locked_until: null });
  // 2. Remove from both buckets, whatever the record says about where the file is, and confirm.
  for (const doc of docs) {
    await d.store.remove(d.quarantineBucket, [doc.storage_path]);
    await d.store.remove(d.releasedBucket, [doc.storage_path]);
    if ((await d.store.exists(d.quarantineBucket, doc.storage_path)) || (await d.store.exists(d.releasedBucket, doc.storage_path))) { d.log('erasure_files_remaining', { application: app.id, document: doc.id }); return { ok: false, code: 'files_remaining' }; }
  }
  // 3. Backup copies. Without a reachable backup store the copy stays marked (backed up, deleted, not removed) and the
  //    backup run removes it; a restore never brings back a deleted document.
  let backupPending = 0;
  for (const doc of docs) {
    if (!doc.backed_up_at || doc.backup_removed_at) continue;
    try {
      if (!d.backup) throw new Error('no backup store');
      await d.backup.remove(doc.id);
      await d.db.update('careers_application_documents', `id=eq.${doc.id}&backup_removed_at=is.null`, { backup_removed_at: iso(d.nowMs()) });
    } catch { backupPending += 1; }
  }
  // 4 and 5.
  let candidateId = app.candidate_id, state: 'anonymized' | 'already' = 'already';
  const ledger = await d.db.select<{ candidate_id: string | null }>('careers_erasure_log', `select=candidate_id&application_id=eq.${app.id}&scope=in.(anonymized,full)&limit=1`);
  if (!app.anonymized_at) {
    if (!ledger.length) await d.db.insert('careers_erasure_log', { application_id: app.id, candidate_id: app.candidate_id, scope: 'anonymized', reason, erased_by: erasedBy });
    try {
      if ((await d.db.update('careers_applications', `id=eq.${app.id}&anonymized_at=is.null`, { anonymized_at: iso(d.nowMs()) })) === 1) state = 'anonymized';
    } catch { d.log('erasure_refused', { application: app.id }); return { ok: false, code: 'refused' }; }
  } else candidateId = ledger[0]?.candidate_id ?? null;   // the link was removed with the anonymization; the ledger remembers it
  // 6.
  await d.db.update('careers_email_outbox', `application_id=eq.${app.id}&status=in.(pending,failed,sending)`, { status: 'dead', last_error_code: 'erased', locked_until: null });
  // 7.
  const candidate = await eraseCandidate(d, candidateId, reason, erasedBy);
  d.log('application_erased', { application: app.id, reason, state, candidate, documents: docs.length, backup_pending: backupPending });
  return { ok: true, application: state, candidate, documents: docs.length, backup_pending: backupPending };
}

/** Anonymizes the person only when nothing else still describes them. "held": hired or under legal hold (a decision for an Admin). */
export async function eraseCandidate(d: EraseDeps, candidateId: string | null, reason: EraseReason, erasedBy: string | null): Promise<CandidateOutcome> {
  if (!candidateId || !UUID.test(candidateId)) return 'none';
  const c = (await d.db.select<{ id: string; anonymized_at: string | null; retention_class: string }>('careers_candidates', `select=id,anonymized_at,retention_class&id=eq.${candidateId}`))[0];
  if (!c) return 'none';
  if (c.anonymized_at) return 'already';
  if (c.retention_class === 'hired' || c.retention_class === 'legal_hold') return 'held';
  const others = await d.db.select('careers_applications', `select=id&candidate_id=eq.${c.id}&anonymized_at=is.null&limit=1`);
  const merged = await d.db.select('careers_candidates', `select=id&merged_into=eq.${c.id}&anonymized_at=is.null&limit=1`);
  if (others.length || merged.length) return 'kept';
  if (!(await d.db.select('careers_erasure_log', `select=id&candidate_id=eq.${c.id}&scope=eq.full&limit=1`)).length) await d.db.insert('careers_erasure_log', { candidate_id: c.id, scope: 'full', reason, erased_by: erasedBy });
  try { return (await d.db.update('careers_candidates', `id=eq.${c.id}&anonymized_at=is.null`, { anonymized_at: iso(d.nowMs()) })) === 1 ? 'anonymized' : 'already'; }
  catch { d.log('candidate_erasure_refused', { candidate: c.id }); return 'kept'; }   // e.g. an application arrived for this person meanwhile
}
