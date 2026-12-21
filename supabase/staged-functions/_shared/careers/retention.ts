// Retention (provisional periods, configurable in the database, subject to legal review):
//   an application is kept for `recruitment_months` after its vacancy closed; if the candidate consented to future
//   opportunities with that application and has not withdrawn, until `talent_pool_months` after that consent, whichever
//   is later. When the date has passed the application is erased through the same path as a data request.
// Never erased automatically: an application with status Hired, and one whose candidate is marked Hired or Legal hold
// (reported as "held" for an Admin's decision). An application of a vacancy that is still open has no date.
// The same daily run keeps the candidate's talent-pool flag in step with the consent records and reconciles storage.
import { eraseApplication, eraseCandidate, type EraseDeps, type EraseReason } from './erasure.ts';
import { lockedRun, type RunDeps, type RunResult } from './housekeeping.ts';
import { reconcileStorage } from './reconcile.ts';

export interface RetentionDeps extends RunDeps, EraseDeps {}
const iso = (ms: number) => new Date(ms).toISOString();
export function addMonths(at: string, months: number): string {
  const d = new Date(at), day = d.getUTCDate(); d.setUTCDate(1); d.setUTCMonth(d.getUTCMonth() + months);
  d.setUTCDate(Math.min(day, new Date(Date.UTC(d.getUTCFullYear(), d.getUTCMonth() + 1, 0)).getUTCDate())); return d.toISOString();
}
interface Consent { application_id: string | null; candidate_id: string | null; action: string; recorded_at: string }
/** The latest record per application decides; "granted" there means the consent stands. */
function standing(consents: Consent[]): Map<string, string> {
  const latest = new Map<string, Consent>();
  for (const c of [...consents].sort((a, b) => a.recorded_at.localeCompare(b.recorded_at))) if (c.application_id) latest.set(c.application_id, c);
  return new Map([...latest].filter(([, c]) => c.action === 'granted').map(([app, c]) => [app, c.recorded_at]));
}

export function retentionRun(d: RetentionDeps, batch = 25): Promise<RunResult> {
  return lockedRun(d, 'retention_check', 180, async (alive) => {
    let processed = 0, failed = 0, held = 0, dated = 0, flags = 0;
    const s = (await d.db.select<{ recruitment_months: number; talent_pool_months: number }>('careers_retention_settings', 'select=recruitment_months,talent_pool_months&limit=1'))[0];
    if (!s) throw new Error('retention settings missing');
    // 1. Dates. Recalculated on every run, so a changed period, a withdrawn consent or a reopened vacancy takes effect.
    const closedAt = new Map<string, string>();
    for (let offset = 0; offset < 2000 && (await alive()); offset += 200) {
      const apps = await d.db.select<{ id: string; retention_until: string | null; job: { id: string; status: string; updated_at: string } | null }>('careers_applications',
        `select=id,retention_until,job:careers_jobs(id,status,updated_at)&anonymized_at=is.null&order=id.asc&limit=200&offset=${offset}`);
      for (const a of apps) {
        let want: string | null = null;
        if (a.job && (a.job.status === 'closed' || a.job.status === 'archived')) {
          if (!closedAt.has(a.job.id)) {
            const ev = (await d.db.select<{ created_at: string }>('careers_job_events', `select=created_at&job_id=eq.${a.job.id}&new_status=in.(closed,archived)&previous_status=not.in.(closed,archived)&order=created_at.desc&limit=1`))[0];
            closedAt.set(a.job.id, ev?.created_at ?? a.job.updated_at);
          }
          want = addMonths(closedAt.get(a.job.id)!, s.recruitment_months);
          const pool = standing(await d.db.select<Consent>('careers_consents', `select=application_id,candidate_id,action,recorded_at&application_id=eq.${a.id}&purpose=eq.talent_pool`)).get(a.id);
          if (pool) { const until = addMonths(pool, s.talent_pool_months); if (until > want) want = until; }
        }
        if ((a.retention_until === null) !== (want === null) || (want !== null && a.retention_until !== null && Date.parse(a.retention_until) !== Date.parse(want)))
          dated += await d.db.update('careers_applications', `id=eq.${a.id}&anonymized_at=is.null`, { retention_until: want });
      }
      if (apps.length < 200) break;
    }
    // 2. A candidate is in the talent pool only while one of their applications carries a standing consent.
    for (const c of await d.db.select<{ id: string; retention_class: string }>('careers_candidates', 'select=id,retention_class&talent_pool=is.true&anonymized_at=is.null&limit=500')) {
      if (!(await alive())) break;
      if (standing(await d.db.select<Consent>('careers_consents', `select=application_id,candidate_id,action,recorded_at&candidate_id=eq.${c.id}&purpose=eq.talent_pool`)).size > 0) continue;
      flags += await d.db.update('careers_candidates', `id=eq.${c.id}&talent_pool=is.true&anonymized_at=is.null`, { talent_pool: false, ...(c.retention_class === 'talent_pool' ? { retention_class: 'recruitment' } : {}) });
    }
    // 3. Erase what is due.
    const due = await d.db.select<{ id: string; status: string; candidate: { retention_class: string } | null }>('careers_applications',
      `select=id,status,candidate:careers_candidates!careers_applications_candidate_id_fkey(retention_class)&anonymized_at=is.null&retention_until=lt.${iso(d.nowMs())}&order=retention_until.asc&limit=${batch * 4}`);
    for (const a of due) {
      if (processed + failed >= batch || !(await alive())) break;
      if (a.status === 'hired' || a.candidate?.retention_class === 'hired' || a.candidate?.retention_class === 'legal_hold') { held += 1; continue; }
      try { const r = await eraseApplication(d, a.id, 'retention', null); if (r.ok) processed += 1; else failed += 1; } catch { failed += 1; }
    }
    // 3b. A person whose application was erased while the durable record of the person could not be written: completed here.
    for (const e of await d.db.select<{ candidate_id: string | null; reason: string }>('careers_erasure_log', `select=candidate_id,reason&scope=eq.anonymized&candidate_id=not.is.null&erased_at=gt.${iso(d.nowMs() - 14 * 86_400_000)}&order=erased_at.desc&limit=200`)) {
      if (!(await alive())) break;
      try { if ((await eraseCandidate(d, e.candidate_id, e.reason as EraseReason, null)) === 'deferred') failed += 1; } catch { failed += 1; }
    }
    // 4. Storage and records must agree.
    let storage: Record<string, unknown> = { skipped: true };
    if (await alive()) { try { const r = await reconcileStorage(d, alive); storage = r; if (r.failed) failed += r.failed; } catch { d.log('storage_reconcile_failed'); failed += 1; } }
    if (held) d.log('retention_held', { held });
    return { processed, failed, held, dated, flags, storage };
  });
}
