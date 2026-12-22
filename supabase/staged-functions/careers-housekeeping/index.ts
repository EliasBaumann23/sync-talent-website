// STAGED (Package 5, NOT the deployed version). Internal endpoint for an operator: one named maintenance process, or
// everything that is due. In normal operation the processes are started by the inspection worker through
// careers-scanner ("maintain"); this endpoint exists for manual runs, acceptance tests and recovery.
import { operatorTask, restoreDocument, runDue, runTask } from '../_shared/careers/maintenance.ts';
import { safeEqual } from '../_shared/careers/ports.ts';
import { env, maintenanceDeps } from '../_shared/careers/runtime.ts';

Deno.serve(async (req) => {
  const startedMs = Date.now();
  const json = (status: number, body: unknown) => new Response(JSON.stringify(body), { status, headers: { 'Content-Type': 'application/json', 'Cache-Control': 'no-store' } });
  const secret = env('CAREERS_CRON_SECRET'), given = req.headers.get('x-careers-cron') ?? '';
  if (req.method !== 'POST' || secret.length < 32 || !safeEqual(given, secret)) return json(404, { ok: false });   // indistinguishable from a missing function
  let body: Record<string, unknown> = {}; try { const b = await req.json(); if (b && typeof b === 'object') body = b; } catch { /* refused below */ }
  const task = String(body['task'] ?? ''), d = maintenanceDeps(startedMs);
  try {
    if (task === 'due') return json(200, { ok: true, tasks: await runDue(d) });
    if (task === 'backup_restore') return json(200, { ok: true, outcome: await restoreDocument(d, String(body['document_id'] ?? '')) });
    const report = await operatorTask(d, task); if (report) return json(200, report);   // read-only or idempotent; "ok" says whether anything is outstanding
    const run = runTask(d, task);
    // "ok" and the status follow the outcome: a failed process answers 500, so that no operator script can read it as done.
    if (run) { const r = await run; return json(r.outcome === 'failed' ? 500 : 200, { ...r, ok: r.outcome !== 'failed' }); }
  } catch { d.log('housekeeping_endpoint_error', { task: task.slice(0, 20) }); return json(500, { ok: false }); }
  return json(400, { ok: false });
});
