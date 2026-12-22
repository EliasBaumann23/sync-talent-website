// Scheduled processes. There is one trigger: the inspection worker, started by Cloud Scheduler, ends each of its runs
// by asking this backend to do whatever maintenance is due (careers-scanner, action "maintain"). The request carries
// no parameter: which processes run is decided here, from the run register, so a caller cannot choose, repeat or skip
// one. Each process takes its own lock in the register, works to a deadline shorter than that lock and stops at the
// function's time budget; whatever does not fit waits for the next call.
import { backupDue, erasureRecordStatus, reconcileErasureRecords, restoreDocument, verifyBackups, type BackupDeps } from './backup.ts';
import { emailEvents, sendDueEmails, type EmailDeps } from './email.ts';
import { cleanupAbandonedUploads, FUNCTION_BUDGET_MS, lockedRun, type HouseDeps, type RunResult } from './housekeeping.ts';
import { retentionRun, type RetentionDeps } from './retention.ts';

export type MaintenanceDeps = Omit<HouseDeps, 'store'> & EmailDeps & BackupDeps & RetentionDeps;
const MIN = 60_000, HOUR = 60 * MIN;
// every: the process is due when no run SUCCEEDED within this time. A failed run is tried again after `retry`.
export const SCHEDULE = [
  { job: 'email_retry', every: 14 * MIN, retry: 14 * MIN },
  { job: 'upload_cleanup', every: 55 * MIN, retry: 55 * MIN },
  { job: 'limits_purge', every: 23 * HOUR, retry: 55 * MIN },
  { job: 'retention_check', every: 23 * HOUR, retry: 55 * MIN },
  { job: 'cv_backup', every: 23 * HOUR, retry: 55 * MIN },
  { job: 'backup_verify', every: 167 * HOUR, retry: 23 * HOUR },
] as const;
export type Job = (typeof SCHEDULE)[number]['job'];
export const START_RESERVE_MS = 45_000;   // a process is started only if this much of the invocation is left

export function runTask(d: MaintenanceDeps, job: string): Promise<RunResult> | null {
  switch (job) {
    case 'email_retry': return sendDueEmails(d);
    case 'upload_cleanup': return cleanupAbandonedUploads(d);
    case 'limits_purge': return lockedRun(d, 'limits_purge', 60, async () => ({ processed: Number(await d.db.rpc<number>('careers_apply_limits_purge', {})) || 0, failed: 0 }));
    case 'retention_check': return retentionRun(d);
    case 'cv_backup': return backupDue(d);
    case 'backup_verify': return verifyBackups(d);
    default: return null;
  }
}
export async function runDue(d: MaintenanceDeps): Promise<Record<string, unknown>> {
  const out: Record<string, unknown> = {}; const started = d.startedMs ?? d.nowMs();
  // First, on every call: records of erasures made during a backup outage (backup.ts). Reported only when there was something to do.
  try { const r = await reconcileErasureRecords(d); if (r.state !== 'idle' && r.state !== 'complete') out['erasure_records'] = r; } catch { d.log('maintenance_error', { job: 'erasure_records' }); }
  for (const s of SCHEDULE) {
    const since = (ms: number) => new Date(d.nowMs() - ms).toISOString();
    const ok = await d.db.select('careers_job_runs', `select=id&job=eq.${s.job}&status=eq.succeeded&started_at=gt.${since(s.every)}&limit=1`);
    const any = ok.length ? ok : await d.db.select('careers_job_runs', `select=id&job=eq.${s.job}&started_at=gt.${since(s.retry)}&limit=1`);
    if (any.length) continue;
    if (started + FUNCTION_BUDGET_MS - d.nowMs() < START_RESERVE_MS) { out[s.job] = 'deferred'; continue; }
    try { out[s.job] = await runTask(d, s.job); } catch { out[s.job] = 'error'; d.log('maintenance_error', { job: s.job }); }
  }
  return out;
}
/** Operator reports and repairs that are not scheduled processes (no run in the register): read-only, or idempotent. */
export async function operatorTask(d: MaintenanceDeps, task: string): Promise<Record<string, unknown> | null> {
  if (task === 'erasure_records') { const r = await reconcileErasureRecords(d), s = await erasureRecordStatus(d); return { ok: s.store === 'available' && s.pending.length === 0, written: r.written, store: s.store, basis: s.basis, ledger: s.ledger, pending: s.pending.length, confirmed_until: s.confirmed_until }; }
  if (task === 'email_events') return { ok: true, ...(await emailEvents(d)) };
  return null;
}
export { restoreDocument };
