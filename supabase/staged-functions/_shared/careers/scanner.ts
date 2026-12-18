// Contract with the private inspection service (strict PDF inspection + ClamAV), and the release step.
// The service reports two independent results; neither it nor this code can release a document: the database decides.
import type { Db, Log, Store } from './ports.ts';
import { sha256Hex } from './ports.ts';

export interface InspectionRequest { request_id: string; document_id: string; sha256: string; size_bytes: number; bytes: Uint8Array }   // no candidate details, no file name
export interface InspectionResponse {
  request_id: string; document_id: string; sha256: string; size_bytes: number; processed_at: string;
  pdf_inspection: { result: 'passed' | 'rejected' | 'error'; engine: string; reasons?: string[] };
  malware_scan: { result: 'clean' | 'infected' | 'error'; engine: string; signatures?: { version: string; age_hours: number } };
  retryable?: boolean;
}
export interface Scanner { inspect(req: InspectionRequest): Promise<unknown> }
export interface Checks { inspection: 'passed' | 'rejected' | 'error'; inspectionEngine: string | null; scan: 'clean' | 'infected' | 'error'; scanEngine: string | null }
const FAILED: Checks = { inspection: 'error', inspectionEngine: null, scan: 'error', scanEngine: null };
export const MAX_SIGNATURE_AGE_HOURS = 48;

/** Anything missing, malformed, for another request, document or checksum, or based on stale signatures, is a failure. */
export function parseInspectionResponse(raw: unknown, req: InspectionRequest): Checks {
  if (!raw || typeof raw !== 'object') return FAILED;
  const r = raw as Record<string, unknown>; const pi = r['pdf_inspection'] as Record<string, unknown> | undefined; const ms = r['malware_scan'] as Record<string, unknown> | undefined;
  if (r['request_id'] !== req.request_id || r['document_id'] !== req.document_id || r['sha256'] !== req.sha256 || r['size_bytes'] !== req.size_bytes) return FAILED;
  if (!pi || typeof pi !== 'object' || !ms || typeof ms !== 'object') return FAILED;
  const engine = (v: unknown) => (typeof v === 'string' && v.trim() && v.length <= 80 ? v.trim() : null);
  const out: Checks = { ...FAILED };
  if ((pi['result'] === 'passed' || pi['result'] === 'rejected') && engine(pi['engine'])) { out.inspection = pi['result']; out.inspectionEngine = engine(pi['engine']); }
  if ((ms['result'] === 'clean' || ms['result'] === 'infected') && engine(ms['engine'])) {
    const sig = ms['signatures'] as Record<string, unknown> | undefined;
    const fresh = !!sig && typeof sig['age_hours'] === 'number' && sig['age_hours'] >= 0 && sig['age_hours'] <= MAX_SIGNATURE_AGE_HOURS;
    if (ms['result'] === 'infected' || fresh) { out.scan = ms['result']; out.scanEngine = `${engine(ms['engine'])}${sig && typeof sig['version'] === 'string' ? `/${sig['version']}`.slice(0, 20) : ''}`.slice(0, 80); }
  }
  return out;
}
/** Production transport. The identity token comes from the caller (service account, Stage 4.2); never a public URL. */
export function httpScanner(url: string, idToken: () => Promise<string>, fetchFn: typeof fetch = fetch, timeoutMs = 60_000): Scanner {
  return { async inspect(req) {
    const res = await fetchFn(`${url}/v1/inspect`, { method: 'POST', body: req.bytes as BodyInit, signal: AbortSignal.timeout(timeoutMs),
      headers: { Authorization: `Bearer ${await idToken()}`, 'Content-Type': 'application/pdf', 'X-Request-Id': req.request_id, 'X-Document-Id': req.document_id, 'X-Content-Sha256': req.sha256 } });
    if (!res.ok) { await res.body?.cancel(); throw new Error(`scanner ${res.status}`); }
    return res.json();
  } };
}

export interface DocDeps { db: Db; store: Store; scanner: Scanner | null; quarantineBucket: string; releasedBucket: string; maxBytes: number; log: Log; uuid(): string }
export type DocOutcome = 'released' | 'blocked' | 'retry' | 'skipped';
/** Inspects one pending document and releases it only if the database confirms both results for these exact bytes. */
export async function processDocument(d: DocDeps, doc: { id: string; storage_path: string; sha256: string; size_bytes: number; inspection_status?: string; scan_status?: string }): Promise<DocOutcome> {
  if (!d.scanner) return 'skipped';   // no scanner configured: nothing is inspected, nothing is released
  const record = (sha: string, c: Checks) => d.db.rpc<{ ok: boolean; code?: string; inspection_status?: string; scan_status?: string; releasable?: boolean }>('careers_record_document_checks',
    { p_document: doc.id, p_sha256: sha, p_inspection: c.inspection, p_inspection_engine: c.inspectionEngine, p_scan: c.scan, p_scan_engine: c.scanEngine });
  const bytes = await d.store.download(d.quarantineBucket, doc.storage_path, d.maxBytes);
  if (!bytes) { await record(doc.sha256, FAILED); return 'retry'; }
  const sha = await sha256Hex(bytes);
  if (sha !== doc.sha256 || bytes.length !== doc.size_bytes) { await record(sha, FAILED); d.log('document_changed', { document: doc.id }); return 'blocked'; }   // the database stores "checksum_mismatch"
  // Both results already stored for this checksum (an earlier release step did not complete): no second inspection.
  if (!(doc.inspection_status === 'passed' && doc.scan_status === 'clean')) {
    const req: InspectionRequest = { request_id: d.uuid(), document_id: doc.id, sha256: sha, size_bytes: bytes.length, bytes };
    let checks = FAILED;
    try { checks = parseInspectionResponse(await d.scanner.inspect(req), req); } catch { d.log('scanner_unavailable', { document: doc.id }); }
    const r = await record(sha, checks);
    if (!r.ok) return 'retry';
    if (!r.releasable) return r.inspection_status === 'rejected' || r.scan_status === 'infected' ? 'blocked' : 'retry';
  }
  // Release: the bytes written to the staff bucket are the bytes that were hashed and inspected above. A copy left by
  // an interrupted earlier release is removed first; the database row is not released yet, so nobody can have read it.
  await d.store.remove(d.releasedBucket, [doc.storage_path]);
  await d.store.put(d.releasedBucket, doc.storage_path, bytes);
  const back = await d.store.download(d.releasedBucket, doc.storage_path, d.maxBytes);
  if (!back || (await sha256Hex(back)) !== sha) { await d.store.remove(d.releasedBucket, [doc.storage_path]); return 'retry'; }
  const n = await d.db.update('careers_application_documents', `id=eq.${doc.id}&released_at=is.null`, { bucket: d.releasedBucket, released_at: new Date().toISOString() });
  if (n !== 1) { await d.store.remove(d.releasedBucket, [doc.storage_path]); return 'retry'; }   // the database refused: nothing stays in the staff bucket
  await d.store.remove(d.quarantineBucket, [doc.storage_path]);
  return 'released';
}
