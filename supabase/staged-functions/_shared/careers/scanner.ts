// Contract with the private inspection service (strict PDF inspection + ClamAV), and the release step.
// Revision 3 (keyless pull): the service is a worker that ASKS for work (pull.ts) and reports two independent results.
// Neither it nor this code can release a document on its own word: the database decides.
import type { Db, Log, Store } from './ports.ts';
import { sha256Hex } from './ports.ts';

export interface InspectionRequest { request_id: string; document_id: string; sha256: string; size_bytes: number }   // what a lease names; no candidate details, no file name
export interface InspectionResponse {
  request_id: string; document_id: string; sha256: string; size_bytes: number; processed_at: string; policy_version: string;
  pdf_inspection: { result: 'passed' | 'rejected' | 'error'; engine: string; reasons: string[] };
  malware_scan: { result: 'clean' | 'infected' | 'error'; engine: string; code?: string; signatures?: { version: string; age_hours: number; built_at: string } };
  retryable: boolean;
}
export interface Checks { inspection: 'passed' | 'rejected' | 'error'; inspectionEngine: string | null; scan: 'clean' | 'infected' | 'error'; scanEngine: string | null }
export const FAILED: Checks = { inspection: 'error', inspectionEngine: null, scan: 'error', scanEngine: null };

// ---- Contract constants (ATLAS-SCN-01) -------------------------------------------------------------------------------
export const EXPECTED_POLICY_VERSION = '1.1.0';       // must equal POLICY_VERSION in services/careers-scanner/app/policy.py
export const MAX_SIGNATURE_AGE_HOURS = 48;
export const MAX_ANSWER_AGE_MS = 10 * 60_000;         // an answer must have been produced for this lease, now
export const MAX_CLOCK_SKEW_MS = 5 * 60_000;          // a signature build time may not lie further in the future than this
export const MAX_RESPONSE_BYTES = 16_384;             // one request of the worker (its answer is at most 4,096 bytes), or one key set read by this code
// A stored "passed + clean" pair (release interrupted) may be released without a second inspection for at most this long,
// measured from the older of the two stored result times. Must equal the interval in careers_guard_document and
// careers_record_document_checks (Migration D), which enforce it at release whatever this code believes. An older
// pair is inspected again; the database withdraws it when the fresh results are recorded.
export const MAX_REUSED_RESULT_AGE_MS = 24 * 3600_000;
export const DB_TIMEOUT_MS = 8_000;                   // ports.ts restDb
export const STORE_TIMEOUT_MS = 10_000;               // each storage call (careers-scanner/index.ts)
export const RELEASE_RESERVE_MS = 4 * STORE_TIMEOUT_MS + DB_TIMEOUT_MS;   // 48 s: remove, write, read back, mark, remove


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
/** Reads at most `max` bytes of a request or an answer and parses it as JSON. Longer or unreadable input is an error. */
export async function readBoundedJson(msg: { headers: Headers; body: ReadableStream<Uint8Array> | null }, max = MAX_RESPONSE_BYTES): Promise<unknown> {
  const declared = Number(msg.headers.get('content-length') ?? '0');
  if (!Number.isFinite(declared) || declared > max || !msg.body) { await msg.body?.cancel(); throw new Error('input refused'); }
  const reader = msg.body.getReader(); const buf = new Uint8Array(max); let n = 0;
  for (;;) {
    const { done, value } = await reader.read(); if (done) break;
    if (n + value.length > max) { await reader.cancel(); throw new Error('input too large'); }
    buf.set(value, n); n += value.length;
  }
  return JSON.parse(new TextDecoder('utf-8', { fatal: true }).decode(buf.subarray(0, n)));
}

export interface ReleaseDeps { db: Db; store: Store; quarantineBucket: string; releasedBucket: string; maxBytes: number; log: Log; nowMs(): number; deadlineMs?: number }
export type DocOutcome = 'released' | 'blocked' | 'retry';
export interface StoredDoc { id: string; storage_path: string; sha256: string; size_bytes: number }
type Recorded = { ok: boolean; code?: string; inspection_status?: string; scan_status?: string; releasable?: boolean };
export const recordChecks = (db: Db, document: string, sha: string, c: Checks) => db.rpc<Recorded>('careers_record_document_checks',
  { p_document: document, p_sha256: sha, p_inspection: c.inspection, p_inspection_engine: c.inspectionEngine, p_scan: c.scan, p_scan_engine: c.scanEngine });
/** Positive results are submitted only as the pair of one inspection: a positive result beside an incomplete one is
 *  not submitted. Negative results are always submitted. */
export function pairOnly(c: Checks): Checks {
  if (c.inspection === 'passed' && c.scan === 'error') return { ...c, inspection: 'error', inspectionEngine: null };
  if (c.scan === 'clean' && c.inspection === 'error') return { ...c, scan: 'error', scanEngine: null };
  return c;
}
/** Records the verdict of ONE inspection and compares the database's answer with it. 'pair': both positive results of
 *  this inspection are stored and the database calls the document releasable. Anything else releases nothing. */
export async function recordVerdict(d: ReleaseDeps, doc: StoredDoc, checks: Checks): Promise<'pair' | DocOutcome> {
  const r = await recordChecks(d.db, doc.id, doc.sha256, pairOnly(checks));
  if (!r.ok) return 'retry';
  const blocked = r.inspection_status === 'rejected' || r.scan_status === 'infected';
  if ((checks.inspection === 'rejected' && r.inspection_status !== 'rejected') || (checks.scan === 'infected' && r.scan_status !== 'infected')) {
    d.log('verdict_not_stored', { document: doc.id }); return blocked ? 'blocked' : 'retry';
  }
  if (checks.inspection !== 'passed' || checks.scan !== 'clean') return blocked ? 'blocked' : 'retry';   // negative, or incomplete
  if (r.inspection_status !== 'passed' || r.scan_status !== 'clean' || r.releasable !== true) {
    d.log('verdict_conflict', { document: doc.id }); return blocked ? 'blocked' : 'retry';
  }
  return 'pair';
}
/** The release step, performed by this backend only (the worker has no storage or database access). Both results are
 *  stored for this checksum. The bytes written to the staff bucket are read from quarantine here, hashed here, and
 *  must be the bytes the results were given for; the database then decides whether the release is allowed. */
export async function releaseStoredPair(d: ReleaseDeps, doc: StoredDoc): Promise<DocOutcome> {
  if ((d.deadlineMs ?? Infinity) - d.nowMs() < RELEASE_RESERVE_MS + STORE_TIMEOUT_MS) return 'retry';   // completed by a later poll
  const bytes = await d.store.download(d.quarantineBucket, doc.storage_path, d.maxBytes);
  if (!bytes) { await recordChecks(d.db, doc.id, doc.sha256, FAILED); return 'retry'; }
  const sha = await sha256Hex(bytes);
  if (sha !== doc.sha256 || bytes.length !== doc.size_bytes) { await recordChecks(d.db, doc.id, sha, FAILED); d.log('document_changed', { document: doc.id }); return 'blocked'; }   // the database stores "checksum_mismatch" and withdraws the pair
  // A copy left by an interrupted earlier release is removed first; the database row is not released yet, so nobody can have read it.
  await d.store.remove(d.releasedBucket, [doc.storage_path]);
  await d.store.put(d.releasedBucket, doc.storage_path, bytes);
  const back = await d.store.download(d.releasedBucket, doc.storage_path, d.maxBytes);
  if (!back || (await sha256Hex(back)) !== sha) { await d.store.remove(d.releasedBucket, [doc.storage_path]); return 'retry'; }
  // The database refuses the release if the pair is older than the reuse period, was replaced, or the document was erased.
  let n = 0;
  try { n = await d.db.update('careers_application_documents', `id=eq.${doc.id}&released_at=is.null&inspection_status=eq.passed&scan_status=eq.clean`, { bucket: d.releasedBucket, released_at: new Date().toISOString() }); }
  catch {
    d.log('release_refused', { document: doc.id });
    // Refused, or the answer was lost after the database had already recorded the release. Only the row says which. A
    // release that did happen is completed; if the row cannot be read either, the copy is left for the next run to
    // reconcile (it is replaced or removed there) rather than taken away from under a release that may exist.
    try {
      const row = (await d.db.select<{ released_at: string | null; bucket: string }>('careers_application_documents', `select=released_at,bucket&id=eq.${doc.id}`))[0];
      if (row?.released_at && row.bucket === d.releasedBucket) n = 1;
    } catch { d.log('release_unconfirmed', { document: doc.id }); return 'retry'; }
  }
  if (n !== 1) { await d.store.remove(d.releasedBucket, [doc.storage_path]); return 'retry'; }   // the database refused: nothing stays in the staff bucket
  await d.store.remove(d.quarantineBucket, [doc.storage_path]);
  return 'released';
}
