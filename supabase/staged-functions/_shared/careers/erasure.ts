// Erasure of one application (data request, consent withdrawal, manual decision or expired retention).
// Order, each step safe to repeat: (0) the erasure is recorded in the independent backup store, BEFORE anything else:
// that record is what a database recovery applies to an older export, so an erasure exists outside the database from
// the moment it starts. If the store cannot take the record, nothing is changed and the erasure is refused (fail
// closed; it is repeated when the store answers). The same holds when the store is not set up or its settings are
// invalid: an erasure is never reported complete without its durable record. So that a backup outage cannot block a
// privacy request indefinitely, an Admin may repeat the request with an explicit acknowledgement (staff.ts,
// "backup_outage"): only then, and only when the store really did not take the record in that same call, the erasure
// proceeds in the live systems and answers backup_record "pending" and complete false: it is never reported as complete.
// Before it proceeds, a notice with the identifiers of the erasure (no personal data) must have been accepted for
// delivery to the team mailbox (notice.ts). That notice is the record outside the database AND outside
// the backup store: if the database were lost before the store has the record, a recovery is given the notices and
// applies them like records (backup-tool.ts "ledger"). Without an accepted notice the erasure is refused
// ("notice_unavailable"): an erasure never exists in the database alone. The missing records are written as soon as
// the store answers: by every maintenance call (backup.ts: reconcileErasureRecords), by the daily backup and by the
// weekly check. Automatic (retention) erasures never proceed this way; they fail and are repeated by the next daily run. (1) the files are marked deleted, which at once blocks release and download;
// (2) the stored objects are removed from BOTH buckets and their absence is confirmed; (3) the backup copy is removed,
// or left marked for the backup run; (4) the erasure is recorded in the ledger; (5) the application is anonymized, and
// the database itself empties every personal field, note, file name and link in the same statement; (6) queued emails
// are stopped; (7) the candidate record is anonymized once no other application describes that person.
// The database refuses step 5 unless steps 1 and 4 happened, so no path can anonymize around the file deletion.
import type { Db, FileStore, Log } from './ports.ts';

export type EraseReason = 'retention' | 'data_request' | 'consent_withdrawal' | 'manual';
export interface BackupCopies { remove(documentId: string): Promise<void> }
export interface ErasureRecord { application_id: string | null; candidate_id: string | null; scope: 'anonymized' | 'full'; reason: EraseReason; erased_at: string }
/** The durable erasure record outside the database (backup.ts: erasureRecords). Throws when the store did not confirm it. */
export interface ErasureRecords { record(e: ErasureRecord): Promise<void> }
/** The notice outside the database and the backup store (notice.ts). true only when the provider accepted it. */
export interface ErasureNotice { send(e: ErasureRecord): Promise<boolean> }
export interface EraseDeps { db: Db; store: FileStore; quarantineBucket: string; releasedBucket: string; copies: BackupCopies | null; records: ErasureRecords | null; notice: ErasureNotice | null; log: Log; nowMs(): number }
/** withoutBackupRecord: the Admin's acknowledgement of a backup outage. It has no effect while the store takes the record. */
export interface EraseOptions { withoutBackupRecord?: boolean; /** internal: the application's notice already names this person */ noticed?: boolean }
export type CandidateOutcome = 'anonymized' | 'already' | 'kept' | 'held' | 'none' | 'deferred';   // deferred: the durable record could not be written; repeated by the next call or the daily run
export type EraseResult =
  // complete: false while anything outside the live systems is outstanding (the durable record, or a backup copy still
  // to be removed). earlier: nothing to record in this call. notice: whether a notice was sent to the team mailbox.
  | { ok: true; complete: boolean; application: 'anonymized' | 'already'; candidate: CandidateOutcome; documents: number; backup_pending: number; backup_record: 'stored' | 'pending' | 'earlier'; notice: 'sent' | 'none' }
  | { ok: false; code: 'unknown' | 'files_remaining' | 'refused' | 'ledger_unavailable' | 'notice_unavailable' };

/** Step 0 for one record: the store, or (acknowledged outage only) the notice. Nothing has been changed when this refuses. */
async function durable(d: EraseDeps, e: ErasureRecord, opt: EraseOptions, by: string | null): Promise<'stored' | 'pending' | 'ledger_unavailable' | 'notice_unavailable'> {
  const ids = { ...(e.application_id ? { application: e.application_id } : {}), ...(e.scope === 'full' ? { candidate: e.candidate_id } : {}) };
  try { if (!d.records) throw new Error('no backup store'); await d.records.record(e); return 'stored'; } catch { d.log('erasure_record_unavailable', ids); }
  if (!opt.withoutBackupRecord) return 'ledger_unavailable';
  if (!opt.noticed) {
    let accepted = false; try { accepted = !!d.notice && (await d.notice.send(e)); } catch { /* refused below */ }
    if (!accepted) { d.log('erasure_notice_unavailable', ids); return 'notice_unavailable'; }
  }
  d.log('erasure_without_backup_record', { ...ids, by });
  return 'pending';
}

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const iso = (ms: number) => new Date(ms).toISOString();
interface Doc { id: string; storage_path: string; deleted_at: string | null; backed_up_at: string | null; backup_removed_at: string | null }

export async function eraseApplication(d: EraseDeps, applicationId: string, reason: EraseReason, erasedBy: string | null, opt: EraseOptions = {}): Promise<EraseResult> {
  if (!UUID.test(applicationId)) return { ok: false, code: 'unknown' };
  const app = (await d.db.select<{ id: string; candidate_id: string | null; anonymized_at: string | null }>('careers_applications', `select=id,candidate_id,anonymized_at&id=eq.${applicationId}`))[0];
  if (!app) return { ok: false, code: 'unknown' };
  const docs = await d.db.select<Doc>('careers_application_documents', `select=id,storage_path,deleted_at,backed_up_at,backup_removed_at&application_id=eq.${app.id}`);
  // 0. Durable record first. Nothing has been changed yet; a failure here leaves everything as it was.
  let record: 'stored' | 'pending' | 'earlier' = 'earlier', noticed = false;
  if (!app.anonymized_at) {
    const r = await durable(d, { application_id: app.id, candidate_id: app.candidate_id, scope: 'anonymized', reason, erased_at: iso(d.nowMs()) }, opt, erasedBy);
    if (r === 'ledger_unavailable' || r === 'notice_unavailable') return { ok: false, code: r };
    record = r; noticed = r === 'pending';
  }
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
      if (!d.copies) throw new Error('no backup store');
      await d.copies.remove(doc.id);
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
  // The application's notice names the person as well (a recovery lets the person follow the application), so the
  // person's own record needs no second notice in the same call.
  let sent = noticed;
  const candidate = await eraseCandidate(d, candidateId, reason, erasedBy, { ...opt, noticed }, (pending) => { if (pending) { record = 'pending'; sent = true; } else if (record === 'earlier') record = 'stored'; });
  if (candidate === 'deferred') { d.log('erasure_record_unavailable', { application: app.id, candidate: true }); return { ok: false, code: 'ledger_unavailable' }; }   // the application is anonymized; the person follows on the next call
  const complete = record !== 'pending' && backupPending === 0;
  d.log('application_erased', { application: app.id, reason, state, candidate, documents: docs.length, backup_pending: backupPending, backup_record: record, complete });
  return { ok: true, complete, application: state, candidate, documents: docs.length, backup_pending: backupPending, backup_record: record, notice: sent ? 'sent' : 'none' };
}

/** Anonymizes the person only when nothing else still describes them. "held": hired or under legal hold (a decision for an Admin). */
export async function eraseCandidate(d: EraseDeps, candidateId: string | null, reason: EraseReason, erasedBy: string | null, opt: EraseOptions = {}, recorded?: (pending: boolean) => void): Promise<CandidateOutcome> {
  if (!candidateId || !UUID.test(candidateId)) return 'none';
  const c = (await d.db.select<{ id: string; anonymized_at: string | null; retention_class: string }>('careers_candidates', `select=id,anonymized_at,retention_class&id=eq.${candidateId}`))[0];
  if (!c) return 'none';
  if (c.anonymized_at) return 'already';
  if (c.retention_class === 'hired' || c.retention_class === 'legal_hold') return 'held';
  const others = await d.db.select('careers_applications', `select=id&candidate_id=eq.${c.id}&anonymized_at=is.null&limit=1`);
  const merged = await d.db.select('careers_candidates', `select=id&merged_into=eq.${c.id}&anonymized_at=is.null&limit=1`);
  if (others.length || merged.length) return 'kept';
  const r = await durable(d, { application_id: null, candidate_id: c.id, scope: 'full', reason, erased_at: iso(d.nowMs()) }, opt, erasedBy);
  if (r === 'ledger_unavailable' || r === 'notice_unavailable') return 'deferred';
  recorded?.(r === 'pending');
  if (!(await d.db.select('careers_erasure_log', `select=id&candidate_id=eq.${c.id}&scope=eq.full&limit=1`)).length) await d.db.insert('careers_erasure_log', { candidate_id: c.id, scope: 'full', reason, erased_by: erasedBy });
  try { return (await d.db.update('careers_candidates', `id=eq.${c.id}&anonymized_at=is.null`, { anonymized_at: iso(d.nowMs()) })) === 1 ? 'anonymized' : 'already'; }
  catch { d.log('candidate_erasure_refused', { candidate: c.id }); return 'kept'; }   // e.g. an application arrived for this person meanwhile
}
