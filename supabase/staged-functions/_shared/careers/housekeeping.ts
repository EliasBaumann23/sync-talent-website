// Internal maintenance: abandoned uploads. Each run takes the run-register lock, has a hard deadline shorter than its
// lock, and re-checks that it still owns the lock before every item. Revision 3: the inspection queue is no longer
// driven from here; the worker pulls it through the careers-scanner endpoint (pull.ts).
import type { Db, Log, Store } from './ports.ts';

export interface HouseDeps { db: Db; store: Store; quarantineBucket: string; log: Log; nowMs(): number; startedMs?: number }   // startedMs: when the function invocation began
// Deadlines, inner to outer (ATLAS-SCN-04). The hosting platform ends a function invocation after 150 seconds of wall
// clock (to be confirmed on the hosted plan). Everything a run does must end before that, so that a run always
// finishes its own bookkeeping: work stops at 135 s, and no step is started that could not finish by then.
// A run that the platform ends abruptly loses its lock on its own shortly afterwards.
export const FUNCTION_BUDGET_MS = 135_000;
// A signed upload address stays valid for two hours after it is issued, whatever became of the attempt. Cleanup therefore
// starts 135 minutes after the attempt was opened (15 minutes of margin): by then nothing can arrive at its location any
// more. The database counts every attempt against the caps for the same 135 minutes (careers_upload_intent_open).
export const ABANDONED_AFTER_MINUTES = 135;

export interface RunDeps { db: Db; log: Log; nowMs(): number; startedMs?: number }
/** outcome: "skipped" = another run of the same process holds the lock, nothing was done and nothing is recorded;
 *  "succeeded" / "failed" = exactly what the run register records. Never read "processed: 0, failed: 0" as success. */
export interface RunResult { ran: boolean; outcome: 'succeeded' | 'failed' | 'skipped'; processed: number; failed: number; [extra: string]: unknown }
/** One locked, bounded run of a named process. `alive()` is asked before every item: it is false once the deadline has
 *  passed or the run no longer owns its lock. A run that lost its lock is never recorded as succeeded. */
/** A run may name the reason of its failure in `error_code` (letters, digits, underscore); it is stored in the register. */
export async function lockedRun(d: RunDeps, job: string, lockSeconds: number, work: (alive: () => Promise<boolean>) => Promise<{ processed: number; failed: number; [extra: string]: unknown }>): Promise<RunResult> {
  const id = await d.db.rpc<string | null>('careers_job_start', { p_job: job, p_max_runtime: `${lockSeconds} seconds` });
  if (!id) return { ran: false, outcome: 'skipped', processed: 0, failed: 0 };   // another run is active
  const deadline = Math.min(d.nowMs() + (lockSeconds - 15) * 1000, (d.startedMs ?? d.nowMs()) + FUNCTION_BUDGET_MS);
  const owned = async () => (await d.db.select('careers_job_runs', `select=id&id=eq.${id}&finished_at=is.null&lock_expires_at=gt.now`)).length === 1;
  const alive = async () => d.nowMs() < deadline && (await owned());
  let result: { processed: number; failed: number; [extra: string]: unknown } = { processed: 0, failed: 0 }, ok = true;
  try { result = await work(alive); } catch { ok = false; d.log('housekeeping_error', { job }); }
  let held = false; try { held = await owned(); } catch { /* recorded as lost */ }
  if (!held) d.log('housekeeping_lock_lost', { job });
  const succeeded = held && ok && result.failed === 0, reason = typeof result['error_code'] === 'string' && /^[a-z0-9_]{1,60}$/.test(result['error_code']) ? result['error_code'] : null;
  await d.db.rpc('careers_job_finish', { p_run: id, p_succeeded: succeeded, p_processed: result.processed, p_failed: result.failed, p_error_code: !held ? 'lock_lost' : !ok ? 'run_error' : succeeded ? null : reason });
  return { ran: true, ...result, outcome: succeeded ? 'succeeded' : 'failed' };
}
const run = lockedRun;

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
