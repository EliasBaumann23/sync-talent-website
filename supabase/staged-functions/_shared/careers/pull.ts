// Keyless pull architecture (Revision 3). The inspection worker (Cloud Run, started by Cloud Scheduler) ASKS this
// backend for work and reports its results here. The worker holds no Supabase credential and no storage access: per
// document it receives one short-lived link to that one quarantined file and one lease ticket.
//
//   poll   -> is there work? (also queues failed scans again and completes interrupted releases; no engine needed)
//   lease  -> one document: identifiers, checksum, size, download link, ticket
//   result -> the two results for that lease; recorded and, if the database agrees, released HERE
//   maintain -> at the end of a run: the backend performs whatever scheduled maintenance is due (no parameter, no document)
//
// A valid Google identity alone records nothing: every result needs the ticket of a lease that is still the current
// one on the document row. A ticket binds document, request, checksum, size, lease expiry and the worker's identity
// (HMAC keyed inside this function, derived from the platform's service key; nothing new is stored anywhere), and the
// lease itself is one atomic row update. Accepting a result replaces the lease, so a ticket works once.
import type { Db, Log, Store } from './ports.ts';
import { sha256Hex } from './ports.ts';
import type { Identity } from './google-identity.ts';
import { DB_TIMEOUT_MS, FAILED, MAX_REUSED_RESULT_AGE_MS, RELEASE_RESERVE_MS, STORE_TIMEOUT_MS, parseInspectionResponse, recordChecks, recordVerdict, releaseStoredPair, type DocOutcome, type InspectionRequest } from './scanner.ts';

export interface LeaseStore extends Store { signDownload(bucket: string, path: string, seconds: number): Promise<string> }   // one object, read only
export interface PullDeps { db: Db; store: LeaseStore; ticketSecret: string; quarantineBucket: string; releasedBucket: string; maxBytes: number; log: Log; uuid(): string; nowMs(): number; startedMs?: number }

// Durations, inner to outer. The worker starts a document only if 140 s remain in its run (download 10 + both checks 36
// + report 90); the lease outlives that. The hosting platform ends a function invocation after 150 s (to be confirmed
// on the hosted plan): work here stops at 135 s, and the processing lock set while a result is applied outlives it.
export const LEASE_MS = 300_000, RESULT_LOCK_MS = 180_000, FUNCTION_BUDGET_MS = 135_000;
export const DOWNLOAD_URL_SECONDS = 120;              // the link names one quarantined object and is used once, at once
export const CANDIDATES = 10, MAX_STORED_RELEASES_PER_POLL = 2;
export const REQUEUE_BELOW_ATTEMPTS = 5;              // the database's own ceiling is 12 (Migration D)
export const RETRY_WINDOW_MS = 3 * 24 * 3600_000;     // retries end three days after submission

const T = 'careers_application_documents';
const COLS = 'id,storage_path,sha256,size_bytes,scan_attempts,inspection_status,scan_status,inspected_at,scanned_at,scan_locked_until';
export interface QueueDoc { id: string; storage_path: string; sha256: string; size_bytes: number; scan_attempts: number; inspection_status: string; scan_status: string; inspected_at: string | null; scanned_at: string | null; scan_locked_until: string | null }
export interface Lease extends InspectionRequest { lease_expires_at: string; subject: string }
export interface LeasedDocument extends InspectionRequest { lease_expires_at: string; download_url: string; ticket: string }
type Answer = { status: number; body: Record<string, unknown> };
const iso = (ms: number) => new Date(ms).toISOString();
const deadline = (d: PullDeps) => (d.startedMs ?? d.nowMs()) + FUNCTION_BUDGET_MS;

// ---- Lease ticket ----------------------------------------------------------------------------------------------------
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/, SHA = /^[0-9a-f]{64}$/, STAMP = /^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d\.\d{3}Z$/, SUBJECT = /^\d{6,30}$/;
const enc = new TextEncoder();
const b64url = (b: Uint8Array) => btoa(String.fromCharCode(...b)).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
const fromB64url = (s: string) => Uint8Array.from(atob(s.replace(/-/g, '+').replace(/_/g, '/')), (c) => c.charCodeAt(0));
const hmac = { name: 'HMAC', hash: 'SHA-256' };
async function ticketKey(secret: string): Promise<CryptoKey> {
  if (secret.length < 32) throw new Error('ticket key unavailable');
  const root = await crypto.subtle.importKey('raw', enc.encode(secret), hmac, false, ['sign']);
  return crypto.subtle.importKey('raw', await crypto.subtle.sign('HMAC', root, enc.encode('careers-scanner-lease-ticket-v1')), hmac, false, ['sign', 'verify']);   // used for nothing else
}
export async function signTicket(secret: string, l: Lease): Promise<string> {
  const body = b64url(enc.encode(JSON.stringify([l.document_id, l.request_id, l.sha256, l.size_bytes, l.lease_expires_at, l.subject])));
  return `v1.${body}.${b64url(new Uint8Array(await crypto.subtle.sign('HMAC', await ticketKey(secret), enc.encode(`v1.${body}`))))}`;
}
/** The lease a ticket was issued for, or null: not a ticket, altered, or issued under another key. Expiry and currency are checked by the caller. */
export async function readTicket(secret: string, ticket: unknown): Promise<Lease | null> {
  const m = typeof ticket === 'string' && ticket.length <= 1024 ? /^v1\.([A-Za-z0-9_-]{1,800})\.([A-Za-z0-9_-]{43})$/.exec(ticket) : null;
  if (!m) return null;
  try {
    if (b64url(fromB64url(m[2]!)) !== m[2] || b64url(fromB64url(m[1]!)) !== m[1]) return null;   // one spelling per ticket
    if (!(await crypto.subtle.verify('HMAC', await ticketKey(secret), fromB64url(m[2]!), enc.encode(`v1.${m[1]}`)))) return null;
    const a = JSON.parse(new TextDecoder().decode(fromB64url(m[1]!))) as unknown[];
    if (!Array.isArray(a) || a.length !== 6) return null;
    const [document_id, request_id, sha256, size_bytes, lease_expires_at, subject] = a;
    if (typeof document_id !== 'string' || !UUID.test(document_id) || typeof request_id !== 'string' || !UUID.test(request_id) || typeof sha256 !== 'string' || !SHA.test(sha256)
      || typeof size_bytes !== 'number' || !Number.isInteger(size_bytes) || size_bytes < 1 || typeof lease_expires_at !== 'string' || !STAMP.test(lease_expires_at) || typeof subject !== 'string' || !SUBJECT.test(subject)) return null;
    return { document_id, request_id, sha256, size_bytes, lease_expires_at, subject };
  } catch { return null; }
}

// ---- Queue -----------------------------------------------------------------------------------------------------------
/** Both results stored and recent enough to release without another inspection. NaN (a missing time) fails the comparison. */
export const freshPair = (doc: QueueDoc, nowMs: number) => doc.inspection_status === 'passed' && doc.scan_status === 'clean'
  && nowMs - Math.min(Date.parse(doc.inspected_at ?? ''), Date.parse(doc.scanned_at ?? '')) <= MAX_REUSED_RESULT_AGE_MS;
// Everything not yet released that is neither rejected nor infected, due, inside the retry window and not leased; oldest due first.
const candidates = (d: PullDeps) => d.db.select<QueueDoc>(T, `select=${COLS}&scan_status=in.(pending,clean)&inspection_status=neq.rejected&deleted_at=is.null&released_at=is.null&created_at=gt.${iso(d.nowMs() - RETRY_WINDOW_MS)}`
  + `&scan_next_attempt_at=lte.${iso(d.nowMs())}&or=(scan_locked_until.is.null,scan_locked_until.lt.${iso(d.nowMs())})&order=scan_next_attempt_at.asc&limit=${CANDIDATES}`);
/** The atomic lease: one row update that succeeds only while no unexpired lease exists. Two callers at once: the second
 *  re-reads the row after the first and changes nothing. Also sets the back-off for the next attempt. */
async function take(d: PullDeps, doc: Pick<QueueDoc, 'id' | 'scan_attempts' | 'scan_locked_until'>, ms: number, expired = false): Promise<string | null> {
  const now = d.nowMs(), until = iso(now + ms);
  // The row must still be what the queue showed: not released, not removed, still awaiting a verdict, and either
  // unleased or (expired = true) holding exactly the ended lease that was seen. A document whose state changed since
  // the queue was read, or whose ended lease another request already dealt with, is not taken.
  const lock = expired ? `scan_locked_until=eq.${encodeURIComponent(doc.scan_locked_until ?? '')}&scan_locked_until=lt.${iso(now)}` : `or=(scan_locked_until.is.null,scan_locked_until.lt.${iso(now)})`;
  const n = await d.db.update(T, `id=eq.${doc.id}&released_at=is.null&deleted_at=is.null&scan_status=in.(pending,clean)&inspection_status=neq.rejected&${lock}`,
    { scan_locked_until: until, scan_next_attempt_at: iso(now + Math.min(240, 15 * 2 ** doc.scan_attempts) * 60_000) });
  return n === 1 ? until : null;
}
async function unlock(d: PullDeps, id: string, lock: string): Promise<void> {
  try { await d.db.update(T, `id=eq.${id}&scan_locked_until=eq.${lock}`, { scan_locked_until: null }); } catch { /* the lock expires by itself */ }
}
const releaseDeps = (d: PullDeps) => ({ db: d.db, store: d.store, quarantineBucket: d.quarantineBucket, releasedBucket: d.releasedBucket, maxBytes: d.maxBytes, log: d.log, nowMs: d.nowMs, deadlineMs: deadline(d) });

/** An interrupted release (both results stored, still recent): completed here, without the worker and without its engine. */
export async function completeStored(d: PullDeps, doc: QueueDoc): Promise<DocOutcome | 'not_leased'> {
  const lock = await take(d, doc, RESULT_LOCK_MS); if (!lock) return 'not_leased';
  try { return await releaseStoredPair(releaseDeps(d), doc); } finally { await unlock(d, doc.id, lock); }
}
export async function poll(d: PullDeps): Promise<Answer> {
  // Failed scans are queued again a bounded number of times.
  await d.db.update(T, `scan_status=eq.failed&scan_attempts=lt.${REQUEUE_BELOW_ATTEMPTS}&deleted_at=is.null&released_at=is.null&scan_next_attempt_at=lte.${iso(d.nowMs())}`, { scan_status: 'pending' });
  let waiting = 0, released = 0, tried = 0;
  for (const doc of await candidates(d)) {
    if (!freshPair(doc, d.nowMs())) { waiting += 1; continue; }
    if (tried >= MAX_STORED_RELEASES_PER_POLL || deadline(d) - d.nowMs() < RELEASE_RESERVE_MS + 2 * STORE_TIMEOUT_MS + 2 * DB_TIMEOUT_MS) continue;
    tried += 1;
    try { if ((await completeStored(d, doc)) === 'released') released += 1; } catch { d.log('release_interrupted', { document: doc.id }); }
  }
  return { status: 200, body: { ok: true, waiting, released } };   // waiting: documents that need the worker's engine (at most CANDIDATES are counted)
}
/** Leases exactly this document to this worker, or null when it is leased, released or removed. */
export async function leaseDocument(d: PullDeps, id: Identity, doc: QueueDoc): Promise<LeasedDocument | null> {
  const lease = await take(d, doc, LEASE_MS); if (!lease) return null;
  try {
    // Reconciliation: an unreleased document has no business in the staff bucket. A copy left there by a release that was
    // interrupted before the database recorded it is removed before the document is inspected again.
    await d.store.remove(d.releasedBucket, [doc.storage_path]);
    const l: Lease = { document_id: doc.id, request_id: d.uuid(), sha256: doc.sha256, size_bytes: doc.size_bytes, lease_expires_at: lease, subject: id.sub };
    const download_url = await d.store.signDownload(d.quarantineBucket, doc.storage_path, DOWNLOAD_URL_SECONDS);
    d.log('lease_granted', { document: doc.id, request: l.request_id });
    return { document_id: l.document_id, request_id: l.request_id, sha256: l.sha256, size_bytes: l.size_bytes, lease_expires_at: lease, download_url, ticket: await signTicket(d.ticketSecret, l) };
  } catch (e) { await unlock(d, doc.id, lease); throw e; }
}
export async function leaseNext(d: PullDeps, id: Identity): Promise<Answer> {
  for (const doc of await candidates(d)) {
    if (deadline(d) - d.nowMs() < 2 * STORE_TIMEOUT_MS + 2 * DB_TIMEOUT_MS) break;
    if (freshPair(doc, d.nowMs())) continue;   // completed by poll
    if (doc.scan_locked_until !== null) {
      // An earlier lease ended without a result (worker interrupted, result never arrived). One attempt is counted, so a
      // document that keeps interrupting its worker stops after the bounded number of attempts; it waits for its back-off.
      // Counted once: only the request that replaces exactly this ended lease counts it.
      const lock = await take(d, doc, RESULT_LOCK_MS, true); if (!lock) continue;
      try { await recordChecks(d.db, doc.id, doc.sha256, FAILED); await d.store.remove(d.releasedBucket, [doc.storage_path]); d.log('lease_abandoned', { document: doc.id }); } finally { await unlock(d, doc.id, lock); }
      continue;
    }
    const leased = await leaseDocument(d, id, doc);
    if (leased) return { status: 200, body: { ok: true, document: leased as unknown as Record<string, unknown> } };
  }
  return { status: 200, body: { ok: true, document: null } };
}
export async function submitResult(d: PullDeps, id: Identity, body: Record<string, unknown>): Promise<Answer> {
  const refused = (status: number, code: string, document?: string): Answer => { d.log('result_refused', { code, ...(document ? { document } : {}) }); return { status, body: { ok: false, code } }; };
  const t = await readTicket(d.ticketSecret, body['ticket']);
  if (!t || t.subject !== id.sub) return refused(403, 'ticket_invalid');
  const failure = body['failure'], response = body['response'];
  if ((failure === undefined) === (response === undefined) || (failure !== undefined && failure !== 'download_failed' && failure !== 'checksum_mismatch')) return refused(400, 'malformed', t.document_id);
  const now = d.nowMs();
  if (!(Date.parse(t.lease_expires_at) > now)) return refused(409, 'lease_expired', t.document_id);
  // Single use: the lease named by the ticket must still be the one on the row. It is replaced, in the same row update,
  // by a processing lock that no ticket names: a second or a late copy of this result finds nothing to claim.
  const lock = iso(now + RESULT_LOCK_MS);
  if ((await d.db.update(T, `id=eq.${t.document_id}&released_at=is.null&deleted_at=is.null&scan_locked_until=eq.${t.lease_expires_at}`, { scan_locked_until: lock })) !== 1) return refused(409, 'lease_not_current', t.document_id);
  try {
    const doc = (await d.db.select<QueueDoc>(T, `select=${COLS}&id=eq.${t.document_id}&deleted_at=is.null&released_at=is.null`))[0];
    if (!doc || doc.sha256 !== t.sha256 || doc.size_bytes !== t.size_bytes) return refused(409, 'document_gone', t.document_id);
    const outcome = await apply(d, doc, t, failure !== undefined, response);
    d.log('result_applied', { document: doc.id, request: t.request_id, outcome });
    return { status: 200, body: { ok: true, outcome } };
  } finally { await unlock(d, t.document_id, lock); }
}
async function apply(d: PullDeps, doc: QueueDoc, t: Lease, failed: boolean, response: unknown): Promise<DocOutcome> {
  const r = releaseDeps(d);
  if (failed) {
    // The worker says it could not obtain the leased bytes. Checked here, never taken on its word: only this backend's
    // own reading of the stored file can say that it changed.
    const bytes = await d.store.download(d.quarantineBucket, doc.storage_path, d.maxBytes);
    const sha = bytes ? await sha256Hex(bytes) : doc.sha256;
    await recordChecks(d.db, doc.id, sha, FAILED);   // an attempt is counted; a changed file is stored as "checksum_mismatch"
    if (bytes && (sha !== doc.sha256 || bytes.length !== doc.size_bytes)) { d.log('document_changed', { document: doc.id }); return 'blocked'; }
    return 'retry';
  }
  // The answer must be the answer to THIS lease: request, document, checksum and size are taken from the ticket.
  const verdict = await recordVerdict(r, doc, parseInspectionResponse(response, t, d.nowMs()));
  return verdict === 'pair' ? releaseStoredPair(r, doc) : verdict;
}

// ---- Endpoint --------------------------------------------------------------------------------------------------------
export const IDENTITY_HEADER = 'x-careers-scanner-identity';   // not "Authorization": the hosting gateway inspects that header, and this token is not the gateway's
export interface ScannerRequest { method: string; identity: string | null; body(): Promise<unknown> }   // body(): bounded read, called only after the caller is verified
let lastRefusalLogged = -Infinity;
export async function handleScanner(req: ScannerRequest, d: PullDeps & { verify(token: unknown): Promise<Identity>; maintain?: () => Promise<Record<string, unknown>> }): Promise<Answer> {
  const hidden: Answer = { status: 404, body: { ok: false } };   // indistinguishable from a missing function
  if (req.method !== 'POST' || !req.identity || !/^[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/.test(req.identity) || req.identity.length > 4096) return hidden;
  let id: Identity;
  try { id = await d.verify(req.identity); } catch (e) {
    // At most one log line a minute, whatever arrives: refused callers cannot fill the log.
    if (d.nowMs() - lastRefusalLogged >= 60_000) { lastRefusalLogged = d.nowMs(); d.log('scanner_identity_refused', { code: (e as { code?: string }).code ?? 'error' }); }
    return hidden;
  }
  let body: unknown; try { body = await req.body(); } catch { return { status: 400, body: { ok: false, code: 'malformed' } }; }
  if (!body || typeof body !== 'object' || Array.isArray(body)) return { status: 400, body: { ok: false, code: 'malformed' } };
  const b = body as Record<string, unknown>;
  try {
    if (b['action'] === 'poll') return await poll(d);
    if (b['action'] === 'lease') return await leaseNext(d, id);
    if (b['action'] === 'result') return await submitResult(d, id, b);
    // No parameter is read: the backend alone decides which scheduled processes are due (maintenance.ts).
    if (b['action'] === 'maintain' && d.maintain) return { status: 200, body: { ok: true, tasks: await d.maintain() } };
  } catch { d.log('scanner_endpoint_error', { action: String(b['action']).slice(0, 10) }); return { status: 500, body: { ok: false, code: 'temporary' } }; }
  return { status: 400, body: { ok: false, code: 'malformed' } };
}
