// Internal maintenance: abandoned uploads and the inspection queue. Each run takes the run-register lock, has a hard
// deadline shorter than its lock, and re-checks that it still owns the lock before every item.
import type { Db, Log, Store } from './ports.ts';
import { processDocument, type DocDeps } from './scanner.ts';

export interface HouseDeps { db: Db; store: Store; quarantineBucket: string; log: Log; nowMs(): number }
// A signed upload address stays valid for two hours after it is issued, whatever became of the attempt. Cleanup therefore
// starts 135 minutes after the attempt was opened (15 minutes of margin): by then nothing can arrive at its location any
// more. The database counts every attempt against the caps for the same 135 minutes (careers_upload_intent_open).
export const ABANDONED_AFTER_MINUTES = 135;

async function run(d: HouseDeps, job: string, lockSeconds: number, work: (alive: () => Promise<boolean>) => Promise<{ processed: number; failed: number }>) {
  const id = await d.db.rpc<string | null>('careers_job_start', { p_job: job, p_max_runtime: `${lockSeconds} seconds` });
  if (!id) return { ran: false, processed: 0, failed: 0 };   // another run is active
  const deadline = d.nowMs() + (lockSeconds - 15) * 1000;
  const alive = async () => d.nowMs() < deadline && (await d.db.select('careers_job_runs', `select=id&id=eq.${id}&finished_at=is.null&lock_expires_at=gt.now`)).length === 1;
  let result = { processed: 0, failed: 0 }, ok = true;
  try { result = await work(alive); } catch { ok = false; d.log('housekeeping_error', { job }); }
  await d.db.rpc('careers_job_finish', { p_run: id, p_succeeded: ok && result.failed === 0, p_processed: result.processed, p_failed: result.failed, p_error_code: ok ? null : 'run_error' });
  return { ran: true, ...result };
}

export function cleanupAbandonedUploads(d: HouseDeps, batch = 50) {
  return run(d, 'upload_cleanup', 120, async (alive) => {
    const cutoff = new Date(d.nowMs() - ABANDONED_AFTER_MINUTES * 60_000).toISOString();
    const rows = await d.db.select<{ id: string; storage_path: string }>('careers_upload_intents', `select=id,storage_path&consumed_at=is.null&removed_at=is.null&created_at=lt.${cutoff}&order=created_at.asc&limit=${batch}`);
    let processed = 0, failed = 0;
    for (const row of rows) {
      if (!(await alive())) break;
      try {
        // Claim first, remove second. The database makes this claim and a finalization of the same attempt wait for each
        // other: whichever comes second sees the other's result, so the file of an accepted application is never removed.
        if ((await d.db.update('careers_upload_intents', `id=eq.${row.id}&consumed_at=is.null&removed_at=is.null`, { removed_at: new Date(d.nowMs()).toISOString() })) !== 1) continue;
        try { await d.store.remove(d.quarantineBucket, [row.storage_path]); processed += 1; }                    // harmless if nothing was uploaded
        catch { await d.db.update('careers_upload_intents', `id=eq.${row.id}&consumed_at=is.null`, { removed_at: null }); failed += 1; }   // try again next run; the attempt itself stays expired
      } catch { failed += 1; }
    }
    // Finished attempts: once the file has left quarantine (released or deleted), its location could be written again
    // until the signed address expires. Sweep it once after that, then mark the attempt.
    const done = await d.db.select<{ id: string; storage_path: string }>('careers_upload_intents', `select=id,storage_path&consumed_at=not.is.null&removed_at=is.null&created_at=lt.${cutoff}&order=created_at.asc&limit=${batch}`);
    for (const row of done) {
      if (!(await alive())) break;
      try {
        const [first, second] = row.storage_path.split('/');
        const still = await d.db.select('careers_application_documents', `select=id&storage_path=eq.${first}%2F${second}&bucket=eq.${d.quarantineBucket}&deleted_at=is.null&limit=1`);
        if (still.length) continue;   // the document is still in quarantine: its object must stay
        await d.store.remove(d.quarantineBucket, [row.storage_path]);
        processed += await d.db.update('careers_upload_intents', `id=eq.${row.id}&removed_at=is.null`, { removed_at: new Date(d.nowMs()).toISOString() });
      } catch { failed += 1; }
    }
    return { processed, failed };
  });
}

export function inspectPendingDocuments(d: HouseDeps & DocDeps, batch = 5) {
  return run(d, 'scan_retry', 300, async (alive) => {
    if (!d.scanner) return { processed: 0, failed: 0 };
    const now = new Date(d.nowMs()).toISOString();
    // Failed scans are queued again a bounded number of times (the database caps attempts at 12; this stops at 5).
    await d.db.update('careers_application_documents', `scan_status=eq.failed&scan_attempts=lt.5&deleted_at=is.null&released_at=is.null&scan_next_attempt_at=lte.${now}`, { scan_status: 'pending' });
    // Everything not yet released that is neither rejected nor infected: a scan still pending, an inspection still
    // pending, or both results stored but the release step not completed. Retries end three days after submission.
    const since = new Date(d.nowMs() - 3 * 24 * 3600_000).toISOString();
    const docs = await d.db.select<{ id: string; storage_path: string; sha256: string; size_bytes: number; scan_attempts: number; inspection_status: string; scan_status: string }>('careers_application_documents',
      `select=id,storage_path,sha256,size_bytes,scan_attempts,inspection_status,scan_status&scan_status=in.(pending,clean)&inspection_status=neq.rejected&deleted_at=is.null&released_at=is.null&created_at=gt.${since}&scan_next_attempt_at=lte.${now}&or=(scan_locked_until.is.null,scan_locked_until.lt.${now})&order=scan_next_attempt_at.asc&limit=${batch}`);
    // Nothing is attempted, and no attempt is counted, until the inspection service reports its engine loaded.
    const started = d.nowMs();
    if (docs.length && d.scanner.warm && !(await d.scanner.warm())) { d.log('scanner_not_ready', { waiting: docs.length }); return { processed: 0, failed: 0 }; }
    let processed = 0, failed = 0;
    for (const doc of docs) {
      if (!(await alive()) || d.nowMs() - started > 85_000) break;   // the rest waits for the next run: the function has a hard time limit
      // Per-document lease with back-off, so a crash or a second worker cannot process the same file at the same time.
      const lease = new Date(d.nowMs() + 5 * 60_000).toISOString(), next = new Date(d.nowMs() + Math.min(240, 15 * 2 ** doc.scan_attempts) * 60_000).toISOString();
      if ((await d.db.update('careers_application_documents', `id=eq.${doc.id}&released_at=is.null&or=(scan_locked_until.is.null,scan_locked_until.lt.${now})`, { scan_locked_until: lease, scan_next_attempt_at: next })) !== 1) continue;
      try { const outcome = await processDocument(d, doc); if (outcome === 'retry') failed += 1; else processed += 1; } catch { failed += 1; }
    }
    return { processed, failed };
  });
}
