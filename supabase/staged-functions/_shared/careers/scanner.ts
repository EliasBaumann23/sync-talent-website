// Contract with the private inspection service (strict PDF inspection + ClamAV), and the release step.
// The service reports two independent results; neither it nor this code can release a document: the database decides.
import type { Db, Log, Store } from './ports.ts';
import { sha256Hex } from './ports.ts';

export interface InspectionRequest { request_id: string; document_id: string; sha256: string; size_bytes: number; bytes: Uint8Array }   // no candidate details, no file name
export interface InspectionResponse {
  request_id: string; document_id: string; sha256: string; size_bytes: number; processed_at: string; policy_version: string;
  pdf_inspection: { result: 'passed' | 'rejected' | 'error'; engine: string; reasons: string[] };
  malware_scan: { result: 'clean' | 'infected' | 'error'; engine: string; code?: string; signatures?: { version: string; age_hours: number; built_at: string } };
  retryable: boolean;
}
/** warm(): true once the service reports its engine loaded AND its signatures usable. Optional; a scanner without it is assumed ready. */
export interface Scanner { inspect(req: InspectionRequest): Promise<unknown>; warm?(): Promise<boolean> }
/** The service itself says it cannot work right now (busy, loading, signatures unusable). Not a statement about the document. */
export class ScannerUnavailable extends Error { constructor(public status: number) { super(`scanner unavailable ${status}`); } }
export interface Checks { inspection: 'passed' | 'rejected' | 'error'; inspectionEngine: string | null; scan: 'clean' | 'infected' | 'error'; scanEngine: string | null }
const FAILED: Checks = { inspection: 'error', inspectionEngine: null, scan: 'error', scanEngine: null };

// ---- Contract constants (ATLAS-SCN-01) -------------------------------------------------------------------------------
export const EXPECTED_POLICY_VERSION = '1.1.0';       // must equal POLICY_VERSION in services/careers-scanner/app/policy.py
export const MAX_SIGNATURE_AGE_HOURS = 48;
export const MAX_ANSWER_AGE_MS = 10 * 60_000;         // an answer must have been produced for this call, now
export const MAX_CLOCK_SKEW_MS = 5 * 60_000;          // a signature build time may not lie further in the future than this
export const MAX_RESPONSE_BYTES = 16_384;             // the service never sends more than 4,096 bytes
// A stored "passed + clean" pair (release interrupted) may be reused without a second inspection for at most this long,
// measured from the older of the two stored result times. Must equal the interval in careers_guard_document and
// careers_record_document_checks (Migration D), which enforce it at release whatever this code believes. An older
// pair is inspected again; the database withdraws it when the fresh results are recorded.
export const MAX_REUSED_RESULT_AGE_MS = 24 * 3600_000;
// ---- Deadlines, inner to outer (ATLAS-SCN-04; the service's own limits are in app/server.py) ---------------------------
export const SERVICE_REQUEST_BUDGET_MS = 45_000;      // the service answers /v1/inspect within this, by construction
export const INSPECT_TIMEOUT_MS = 50_000;             // this call gives up after the service must have answered
export const WARM_TIMEOUT_MS = 40_000;                // whole readiness wait; the service answers /readyz within 38 s
export const TOKEN_TIMEOUT_MS = 8_000;                // google.ts
export const DB_TIMEOUT_MS = 8_000;                   // ports.ts restDb
export const STORE_TIMEOUT_MS = 10_000;               // careers-housekeeping/index.ts, each storage call
export const INSPECT_RESERVE_MS = TOKEN_TIMEOUT_MS + INSPECT_TIMEOUT_MS + DB_TIMEOUT_MS;   // 66 s: token, call, recording the results
export const RELEASE_RESERVE_MS = 4 * STORE_TIMEOUT_MS + DB_TIMEOUT_MS;                    // 48 s: remove, write, read back, mark, remove

const STAMP = /^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d(\.\d{1,3})?Z$/;
const CODE = /^[a-z0-9_]{1,40}$/;
/** Anything missing, malformed, for another request, document or checksum, not produced just now, from another policy
 *  version, internally inconsistent, or "clean" on signatures whose age THIS code cannot confirm, is a failure. */
export function parseInspectionResponse(raw: unknown, req: InspectionRequest, nowMs: number = Date.now()): Checks {
  if (!raw || typeof raw !== 'object' || Array.isArray(raw)) return FAILED;
  const r = raw as Record<string, unknown>; const pi = r['pdf_inspection'] as Record<string, unknown> | undefined; const ms = r['malware_scan'] as Record<string, unknown> | undefined;
  if (r['request_id'] !== req.request_id || r['document_id'] !== req.document_id || r['sha256'] !== req.sha256 || r['size_bytes'] !== req.size_bytes) return FAILED;
  const at = typeof r['processed_at'] === 'string' && STAMP.test(r['processed_at']) ? Date.parse(r['processed_at']) : NaN;
  if (!Number.isFinite(at) || Math.abs(nowMs - at) > MAX_ANSWER_AGE_MS) return FAILED;
  if (!pi || typeof pi !== 'object' || !ms || typeof ms !== 'object') return FAILED;
  if (r['policy_version'] !== EXPECTED_POLICY_VERSION) return FAILED;                              // another policy decided: not this contract
  const results = [pi['result'], ms['result']];
  if (!['passed', 'rejected', 'error'].includes(results[0] as string) || !['clean', 'infected', 'error'].includes(results[1] as string)) return FAILED;
  if (r['retryable'] !== (results[0] === 'error' || results[1] === 'error')) return FAILED;       // the answer contradicts itself
  const engine = (v: unknown) => (typeof v === 'string' && v.trim() && v.length <= 80 ? v.trim() : null);
  const out: Checks = { ...FAILED };
  const reasons = pi['reasons'], pdfEngine = engine(pi['engine']);
  const reasonsOk = Array.isArray(reasons) && reasons.length <= 20 && reasons.every((x) => typeof x === 'string' && CODE.test(x));
  if (pdfEngine?.startsWith(`sync-pdf-policy/${EXPECTED_POLICY_VERSION} `) && reasonsOk
      && ((pi['result'] === 'passed' && reasons.length === 0) || (pi['result'] === 'rejected' && reasons.length > 0))) { out.inspection = pi['result'] as 'passed' | 'rejected'; out.inspectionEngine = pdfEngine; }
  const scanEngine = engine(ms['engine']);
  if ((ms['result'] === 'clean' || ms['result'] === 'infected') && scanEngine && ms['code'] === undefined) {
    const sig = ms['signatures'] as Record<string, unknown> | undefined;
    const version = sig && typeof sig['version'] === 'string' && /^[0-9]{1,10}$/.test(sig['version']) ? sig['version'] : null;
    // The age is calculated here from the signature build time; the service's own figure is only cross-checked.
    const built = sig && typeof sig['built_at'] === 'string' && STAMP.test(sig['built_at']) ? Date.parse(sig['built_at']) : NaN;
    const ageH = (nowMs - built) / 3600_000, said = sig ? sig['age_hours'] : undefined;
    const fresh = version !== null && Number.isFinite(built) && built <= nowMs + MAX_CLOCK_SKEW_MS && ageH <= MAX_SIGNATURE_AGE_HOURS
      && typeof said === 'number' && Number.isFinite(said) && said >= 0 && said <= MAX_SIGNATURE_AGE_HOURS && Math.abs(said - Math.max(0, ageH)) <= 0.25;
    if (ms['result'] === 'infected' || fresh) { out.scan = ms['result']; out.scanEngine = `${scanEngine}${version ? `/${version}` : ''}`.slice(0, 80); }   // a detection stands whatever the signature age
  }
  return out;
}
/** Reads at most `max` bytes of an answer and parses it as JSON. A longer or unreadable answer is an error. */
export async function readBoundedJson(res: Response, max = MAX_RESPONSE_BYTES): Promise<unknown> {
  const declared = Number(res.headers.get('content-length') ?? '0');
  if (!Number.isFinite(declared) || declared > max || !res.body) { await res.body?.cancel(); throw new Error('scanner answer refused'); }
  const reader = res.body.getReader(); const buf = new Uint8Array(max); let n = 0;
  for (;;) {
    const { done, value } = await reader.read(); if (done) break;
    if (n + value.length > max) { await reader.cancel(); throw new Error('scanner answer too large'); }
    buf.set(value, n); n += value.length;
  }
  return JSON.parse(new TextDecoder('utf-8', { fatal: true }).decode(buf.subarray(0, n)));
}
/** Production transport: private Cloud Run service, Google-signed identity token on every call, never a public URL.
 *  Sends the bytes, their checksum and two opaque identifiers. No name, email, file name or application detail. */
export function httpScanner(url: string, idToken: () => Promise<string>, fetchFn: typeof fetch = fetch, timeoutMs = INSPECT_TIMEOUT_MS, warmMs = WARM_TIMEOUT_MS): Scanner {
  return {
    async inspect(req) {
      const res = await fetchFn(`${url}/v1/inspect`, { method: 'POST', body: req.bytes as BodyInit, signal: AbortSignal.timeout(timeoutMs), redirect: 'error',
        headers: { Authorization: `Bearer ${await idToken()}`, 'Content-Type': 'application/pdf', 'X-Request-Id': req.request_id, 'X-Document-Id': req.document_id, 'X-Content-Sha256': req.sha256 } });
      if (!res.ok) { await res.body?.cancel(); if (res.status === 503 || res.status === 429) throw new ScannerUnavailable(res.status); throw new Error(`scanner ${res.status}`); }
      return readBoundedJson(res);
    },
    // The service loads its signatures after a cold start and answers 200 only when they are loaded, verified and
    // current. Each call is held open by the service while it works (the platform only gives it processor time during
    // a request), so this waits instead of polling.
    async warm() {
      const until = Date.now() + warmMs;
      for (let i = 0; i < 4 && Date.now() < until; i++) {
        try {
          const res = await fetchFn(`${url}/readyz`, { method: 'GET', signal: AbortSignal.timeout(Math.max(1000, until - Date.now())), redirect: 'error', headers: { Authorization: `Bearer ${await idToken()}` } });
          await res.body?.cancel();
          if (res.ok) return true;
          if (res.status !== 503) return false;      // refused (not authorized, not found): waiting does not help
        } catch { /* timed out or unreachable: try again while time remains */ }
      }
      return false;
    },
  };
}

export interface DocDeps { db: Db; store: Store; scanner: Scanner | null; quarantineBucket: string; releasedBucket: string; maxBytes: number; log: Log; uuid(): string; nowMs?(): number; deadlineMs?: number }
// 'deferred': nothing was recorded and no attempt was counted (service unavailable, or not enough time left in this run).
export type DocOutcome = 'released' | 'blocked' | 'retry' | 'skipped' | 'deferred';
export interface PendingDoc { id: string; storage_path: string; sha256: string; size_bytes: number; inspection_status?: string; scan_status?: string; inspected_at?: string | null; scanned_at?: string | null }
/** Positive results are submitted only as the pair of one inspection: a positive result beside an incomplete one is
 *  not submitted. Negative results are always submitted. */
export function pairOnly(c: Checks): Checks {
  if (c.inspection === 'passed' && c.scan === 'error') return { ...c, inspection: 'error', inspectionEngine: null };
  if (c.scan === 'clean' && c.inspection === 'error') return { ...c, scan: 'error', scanEngine: null };
  return c;
}
/** Inspects one pending document and releases it only if the database confirms both results for these exact bytes. */
export async function processDocument(d: DocDeps, doc: PendingDoc): Promise<DocOutcome> {
  if (!d.scanner) return 'skipped';   // no scanner configured: nothing is inspected, nothing is released
  const now = () => d.nowMs?.() ?? Date.now(), left = () => (d.deadlineMs ?? Infinity) - now();
  const record = (sha: string, c: Checks) => d.db.rpc<{ ok: boolean; code?: string; inspection_status?: string; scan_status?: string; releasable?: boolean }>('careers_record_document_checks',
    { p_document: doc.id, p_sha256: sha, p_inspection: c.inspection, p_inspection_engine: c.inspectionEngine, p_scan: c.scan, p_scan_engine: c.scanEngine });
  // Both results already stored for this checksum (an earlier release step did not complete): no second inspection
  // while both are recent enough. NaN (a missing time) fails the comparison. An older pair is inspected again.
  const oldest = Math.min(Date.parse(doc.inspected_at ?? ''), Date.parse(doc.scanned_at ?? ''));
  const stored = doc.inspection_status === 'passed' && doc.scan_status === 'clean' && now() - oldest <= MAX_REUSED_RESULT_AGE_MS;
  if (!stored && doc.inspection_status === 'passed' && doc.scan_status === 'clean') d.log('stored_results_too_old', { document: doc.id });
  if (!stored && left() < INSPECT_RESERVE_MS + STORE_TIMEOUT_MS) return 'deferred';
  const bytes = await d.store.download(d.quarantineBucket, doc.storage_path, d.maxBytes);
  if (!bytes) { await record(doc.sha256, FAILED); return 'retry'; }
  const sha = await sha256Hex(bytes);
  if (sha !== doc.sha256 || bytes.length !== doc.size_bytes) { await record(sha, FAILED); d.log('document_changed', { document: doc.id }); return 'blocked'; }   // the database stores "checksum_mismatch" and withdraws a stored pair
  if (!stored) {
    const req: InspectionRequest = { request_id: d.uuid(), document_id: doc.id, sha256: sha, size_bytes: bytes.length, bytes };
    let checks = FAILED;
    try { checks = parseInspectionResponse(await d.scanner.inspect(req), req, now()); }
    catch (e) {
      if (e instanceof ScannerUnavailable) { d.log('scanner_not_available', { document: doc.id, status: e.status }); return 'deferred'; }   // no attempt is counted
      d.log('scanner_unavailable', { document: doc.id });
    }
    const r = await record(sha, pairOnly(checks));
    if (!r.ok) return 'retry';
    // The database's answer is compared with the verdict of THIS inspection; nothing is released on any difference.
    const blocked = r.inspection_status === 'rejected' || r.scan_status === 'infected';
    if ((checks.inspection === 'rejected' && r.inspection_status !== 'rejected') || (checks.scan === 'infected' && r.scan_status !== 'infected')) {
      d.log('verdict_not_stored', { document: doc.id }); return blocked ? 'blocked' : 'retry';
    }
    if (checks.inspection !== 'passed' || checks.scan !== 'clean') return blocked ? 'blocked' : 'retry';   // negative, or incomplete
    if (r.inspection_status !== 'passed' || r.scan_status !== 'clean' || r.releasable !== true) {
      d.log('verdict_conflict', { document: doc.id }); return blocked ? 'blocked' : 'retry';
    }
  }
  if (left() < RELEASE_RESERVE_MS) return 'retry';   // both results are stored; the release is completed by the next run
  // Release: the bytes written to the staff bucket are the bytes that were hashed and inspected above. A copy left by
  // an interrupted earlier release is removed first; the database row is not released yet, so nobody can have read it.
  await d.store.remove(d.releasedBucket, [doc.storage_path]);
  await d.store.put(d.releasedBucket, doc.storage_path, bytes);
  const back = await d.store.download(d.releasedBucket, doc.storage_path, d.maxBytes);
  if (!back || (await sha256Hex(back)) !== sha) { await d.store.remove(d.releasedBucket, [doc.storage_path]); return 'retry'; }
  // The database refuses the release if the pair is older than the reuse period, was replaced, or the document was erased.
  let n = 0;
  try { n = await d.db.update('careers_application_documents', `id=eq.${doc.id}&released_at=is.null&inspection_status=eq.passed&scan_status=eq.clean`, { bucket: d.releasedBucket, released_at: new Date().toISOString() }); }
  catch { d.log('release_refused', { document: doc.id }); }
  if (n !== 1) { await d.store.remove(d.releasedBucket, [doc.storage_path]); return 'retry'; }   // the database refused: nothing stays in the staff bucket
  await d.store.remove(d.quarantineBucket, [doc.storage_path]);
  return 'released';
}
