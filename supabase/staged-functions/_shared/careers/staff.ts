// Signed-in recruitment staff: CV download (authorize, then use once) and erasure of an application.
// The caller is always a verified staff session. A download is authorized with the backend key for that verified
// person, and used through that person's OWN session: the database then re-checks the person, the grant and the
// document at that moment. No storage address ever reaches the browser; the file is streamed in the response.
import { erasureRecordStatus, type BackupStore } from './backup.ts';
import { eraseApplication, type EraseDeps, type EraseReason } from './erasure.ts';
import { sha256Hex } from './ports.ts';

import type { Staff } from './session.ts';
export type { Staff };
export interface StaffDeps extends EraseDeps {
  /** The staff member behind a session token, checked with the sign-in service and the staff register; null for anyone else. */
  verifyStaff(sessionToken: string): Promise<Staff | null>;
  /** One database function called as that staff member (their session, never the backend key). */
  asStaff<T>(sessionToken: string, fn: string, args: Record<string, unknown>): Promise<T>;
  maxBytes: number; randomToken(): string;
  backup: BackupStore | null;   // read only here: which erasures have their record (erasure_records)
}
export interface StaffRequest { method: string; authorization: string | null; body: unknown }
export type StaffAnswer = { status: number; body: Record<string, unknown> } | { status: 200; file: Uint8Array; filename: string };

export const GRANT_SECONDS = 120;   // the database allows at most 5 minutes
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const REASONS: readonly string[] = ['data_request', 'consent_withdrawal', 'manual'];
const unavailable: StaffAnswer = { status: 404, body: { ok: false, code: 'unavailable' } };   // one answer for every refusal of a document
const denied: StaffAnswer = { status: 401, body: { ok: false, code: 'unauthorized' } };

export async function handleStaff(req: StaffRequest, d: StaffDeps): Promise<StaffAnswer> {
  if (req.method !== 'POST') return { status: 405, body: { ok: false, code: 'invalid' } };
  const m = /^Bearer ([A-Za-z0-9._-]{20,4096})$/.exec(req.authorization ?? '');
  if (!m) return denied;
  const session = m[1]!;
  let staff: Staff | null;
  try { staff = await d.verifyStaff(session); } catch { d.log('staff_check_unavailable'); return { status: 503, body: { ok: false, code: 'temporary' } }; }
  if (!staff) return denied;
  const b = req.body && typeof req.body === 'object' && !Array.isArray(req.body) ? (req.body as Record<string, unknown>) : {};
  try {
    if (b['action'] === 'grant') return await grant(b, d, staff);
    if (b['action'] === 'download') return await download(b, d, staff, session);
    if (b['action'] === 'erase') return await erase(b, d, staff);
    // Admin only, read-only: the erasures whose record outside the database is still outstanding. Identifiers only.
    if (b['action'] === 'erasure_records') return staff.role !== 'admin' ? { status: 403, body: { ok: false, code: 'forbidden' } } : { status: 200, body: { ok: true, ...(await erasureRecordStatus(d)) } };
  } catch { d.log('staff_error', { action: String(b['action']).slice(0, 12) }); return { status: 503, body: { ok: false, code: 'temporary' } }; }
  return { status: 400, body: { ok: false, code: 'invalid' } };
}

async function grant(b: Record<string, unknown>, d: StaffDeps, staff: Staff): Promise<StaffAnswer> {
  const id = b['document_id'];
  if (typeof id !== 'string' || !UUID.test(id)) return { status: 400, body: { ok: false, code: 'invalid' } };
  const doc = (await d.db.select<{ id: string; application_id: string }>('careers_application_documents', `select=id,application_id&id=eq.${id}&released_at=not.is.null&deleted_at=is.null&inspection_status=eq.passed&scan_status=eq.clean`))[0];
  if (!doc) return unavailable;
  const token = d.randomToken();
  let rows: Array<{ id: string }>;
  // The database checks again: active staff member, clean released document, application not anonymized, short lifetime.
  try { rows = await d.db.insert<{ id: string }>('careers_download_grants', { document_id: doc.id, application_id: doc.application_id, actor_user_id: staff.id, token_sha256: await sha256Hex(token), expires_at: new Date(d.nowMs() + GRANT_SECONDS * 1000).toISOString() }); }
  catch { d.log('grant_refused', { document: doc.id }); return unavailable; }
  d.log('grant_issued', { grant: rows[0]?.id ?? null, document: doc.id });
  return { status: 200, body: { ok: true, token, expires_in: GRANT_SECONDS } };
}

async function download(b: Record<string, unknown>, d: StaffDeps, _staff: Staff, session: string): Promise<StaffAnswer> {
  const token = b['token'];
  if (typeof token !== 'string' || !/^[0-9a-f]{64}$/.test(token)) return unavailable;
  // Used through the staff member's own session. The database marks the grant used only if it belongs to this person,
  // is unused and unexpired, the person is still active staff and the document is still clean, released and present.
  const used = await d.asStaff<{ ok?: boolean; grant_id?: string; document_id?: string }>(session, 'careers_use_download_grant', { p_token: token });
  if (!used || used.ok !== true || typeof used.document_id !== 'string' || !UUID.test(used.document_id)) return unavailable;
  const doc = (await d.db.select<{ id: string; storage_path: string; sha256: string; size_bytes: number; application: { reference: string } | null }>('careers_application_documents',
    `select=id,storage_path,sha256,size_bytes,application:careers_applications(reference)&id=eq.${used.document_id}&released_at=not.is.null&deleted_at=is.null`))[0];
  if (!doc) return unavailable;
  const bytes = await d.store.download(d.releasedBucket, doc.storage_path, d.maxBytes);
  // What is delivered is byte for byte what was inspected and scanned.
  if (!bytes || bytes.length !== doc.size_bytes || (await sha256Hex(bytes)) !== doc.sha256) { d.log('download_integrity_failed', { grant: used.grant_id ?? null, document: doc.id }); return unavailable; }
  d.log('download_started', { grant: used.grant_id ?? null, document: doc.id });
  return { status: 200, file: bytes, filename: `CV-${(doc.application?.reference ?? 'application').replace(/[^A-Za-z0-9-]/g, '')}.pdf` };   // a generated name, never the uploaded one
}

async function erase(b: Record<string, unknown>, d: StaffDeps, staff: Staff): Promise<StaffAnswer> {
  if (staff.role !== 'admin') return { status: 403, body: { ok: false, code: 'forbidden' } };
  const id = b['application_id'], reason = b['reason'];
  if (typeof id !== 'string' || !UUID.test(id) || typeof reason !== 'string' || !REASONS.includes(reason)) return { status: 400, body: { ok: false, code: 'invalid' } };
  // "backup_outage": "acknowledged" is the Admin's decision to erase although the backup store cannot take the durable
  // record right now (erasure.ts). It changes nothing while the store answers. The answer then says complete false and
  // backup_record "pending"; without an accepted notice to the team mailbox it is refused (notice_unavailable).
  if (b['backup_outage'] !== undefined && b['backup_outage'] !== 'acknowledged') return { status: 400, body: { ok: false, code: 'invalid' } };
  const r = await eraseApplication(d, id, reason as EraseReason, staff.id, { withoutBackupRecord: b['backup_outage'] === 'acknowledged' });
  if (!r.ok) return { status: r.code === 'unknown' ? 404 : r.code === 'ledger_unavailable' || r.code === 'notice_unavailable' ? 503 : 409, body: { ok: false, code: r.code === 'unknown' ? 'unavailable' : r.code } };
  return { status: 200, body: { ...r } };
}
