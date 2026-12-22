// Independent, encrypted copies of released CVs outside the main storage (Cloudflare R2 through its S3 interface).
// One copy per document, written once (a CV never changes), encrypted here with a key that the backup store never
// sees. A copy lives exactly as long as its document: erasure removes it, and a restore refuses every document that
// is deleted or whose application is anonymized, so a backup can never bring an erased person back. Each daily run
// also writes an encrypted export of the Careers tables and an encrypted inventory (document ids, checksums and the
// erasure ledger: identifiers only), both taken from ONE database snapshot (careers_export_snapshot, Migration F),
// dated and kept 35 days. A dated export can contain the data of a person erased after it was taken. Therefore every
// erasure is first recorded in this store (erasure/..., written before the database is touched, never expiring), and
// a recovery applies ALL of those records to the export (recoveryLedger + scrubExport). If the records cannot be
// read completely, the recovery stops: an export is never loaded on an unproven ledger.
import { lockedRun, type RunDeps, type RunResult } from './housekeeping.ts';
import type { ErasureRecord, ErasureRecords } from './erasure.ts';
import { sha256Hex, type FileStore } from './ports.ts';
import { r2Problems, type R2Config } from './s3.ts';

export interface BackupStore {
  put(key: string, bytes: Uint8Array): Promise<void>;
  get(key: string): Promise<Uint8Array | null>;          // null: no such object; throws when the store cannot answer
  remove(key: string): Promise<void>;                    // a missing object is not an error
  list(prefix: string): Promise<string[]>;
}
/** Why there is no backup store: nothing set at all, or something set that cannot be used (names only, never values). */
export interface BackupProblem { code: 'backup_not_configured' | 'backup_config_invalid'; invalid: string[] }
export interface BackupDeps extends RunDeps { store: FileStore; releasedBucket: string; maxBytes: number; backup: BackupStore | null; backupKey: string; backupProblem?: BackupProblem | null }

/** The key as its 32 bytes, or null: standard base64 of exactly 32 bytes (44 characters, or 43 without the padding). */
export function backupKeyBytes(secret: string): Uint8Array | null {
  if (!/^[A-Za-z0-9+/]{43}=?$/.test(secret)) return null;
  try { const raw = Uint8Array.from(atob(secret), (c) => c.charCodeAt(0)); return raw.length === 32 ? raw : null; } catch { return null; }
}
/** The five backup settings, normalized (surrounding white space and line breaks removed, trailing "/" of the address
 *  removed) and checked strictly. The backup is usable only when all five are valid; otherwise `problem` says whether
 *  nothing is set or which settings cannot be used. There is no silent "off": every backup process reports the problem. */
export function backupSetup(v: { endpoint: string; bucket: string; accessKeyId: string; secretAccessKey: string; key: string }): { r2: R2Config | null; key: string; problem: BackupProblem | null } {
  const r2 = { endpoint: v.endpoint.trim().replace(/\/+$/, ''), bucket: v.bucket.trim(), accessKeyId: v.accessKeyId.trim(), secretAccessKey: v.secretAccessKey.trim() }, key = v.key.trim();
  if (!r2.endpoint && !r2.bucket && !r2.accessKeyId && !r2.secretAccessKey && !key) return { r2: null, key: '', problem: { code: 'backup_not_configured', invalid: [] } };
  const invalid = [...r2Problems(r2), ...(backupKeyBytes(key) ? [] : ['CAREERS_BACKUP_KEY'])];
  return invalid.length ? { r2: null, key: '', problem: { code: 'backup_config_invalid', invalid } } : { r2, key, problem: null };
}
const unavailable = (d: BackupDeps) => { const p = d.backupProblem ?? { code: 'backup_not_configured' as const, invalid: [] }; d.log('backup_unavailable', { problem: p.code, settings: p.invalid.join(',') }); return { processed: 0, failed: 1, configured: false, error_code: p.code, invalid_settings: p.invalid }; };

export const INVENTORY_DAYS = 35;
const T = 'careers_application_documents';
const MAGIC = new Uint8Array([0x53, 0x43, 0x42, 0x31]);   // "SCB1"
const iso = (ms: number) => new Date(ms).toISOString();
export const copyKey = (documentId: string) => `cv/${documentId}`;
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;

async function key(secret: string): Promise<CryptoKey> {
  const raw = backupKeyBytes(secret.trim());
  if (!raw) throw new Error('backup key must be base64 of exactly 32 bytes');
  return crypto.subtle.importKey('raw', raw as BufferSource, 'AES-GCM', false, ['encrypt', 'decrypt']);
}
/** AES-256-GCM with a fresh nonce; the label (document id or inventory name) is authenticated, so a copy cannot be passed off as another document's. */
export async function seal(secret: string, label: string, bytes: Uint8Array): Promise<Uint8Array> {
  const iv = crypto.getRandomValues(new Uint8Array(12));
  const body = new Uint8Array(await crypto.subtle.encrypt({ name: "AES-GCM", iv: iv as BufferSource, additionalData: new TextEncoder().encode(label) as BufferSource }, await key(secret), bytes as BufferSource));
  const out = new Uint8Array(16 + body.length); out.set(MAGIC, 0); out.set(iv, 4); out.set(body, 16); return out;
}
export async function unseal(secret: string, label: string, sealed: Uint8Array): Promise<Uint8Array | null> {
  if (sealed.length < 33 || !MAGIC.every((b, i) => sealed[i] === b)) return null;
  try { return new Uint8Array(await crypto.subtle.decrypt({ name: 'AES-GCM', iv: sealed.slice(4, 16) as BufferSource, additionalData: new TextEncoder().encode(label) as BufferSource }, await key(secret), sealed.subarray(16) as BufferSource)); }
  catch { return null; }
}
export const backupCopies = (b: BackupStore | null) => (b ? { remove: (documentId: string) => b.remove(copyKey(documentId)) } : null);

interface Doc { id: string; storage_path: string; sha256: string; size_bytes: number }
/** Removes the copies of deleted documents (marked by an erasure that could not reach the store). */
async function removeErased(d: BackupDeps & { backup: BackupStore }, alive: () => Promise<boolean>): Promise<{ removed: number; failed: number }> {
  let removed = 0, failed = 0;
  for (const doc of await d.db.select<{ id: string }>(T, `select=id&deleted_at=not.is.null&backed_up_at=not.is.null&backup_removed_at=is.null&limit=200`)) {
    if (!(await alive())) break;
    try { await d.backup.remove(copyKey(doc.id)); removed += await d.db.update(T, `id=eq.${doc.id}&backup_removed_at=is.null`, { backup_removed_at: iso(d.nowMs()) }); } catch { failed += 1; }
  }
  return { removed, failed };
}

export function backupDue(d: BackupDeps, batch = 10): Promise<RunResult> {
  return lockedRun(d, 'cv_backup', 180, async (alive) => {
    if (!d.backup) return unavailable(d);   // a failed run with its reason in the register, never a success
    const b = { ...d, backup: d.backup };
    const erased = await removeErased(b, alive); let processed = 0, failed = erased.failed;
    // Erasures made while the store could not take their record: written now, before today's export, so that the
    // records in the store are complete again within a day. Not a failure of this run; it is reported and logged.
    let recordsWritten = 0;
    try { recordsWritten = await rewriteErasureRecords(b); if (recordsWritten) d.log('erasure_records_completed', { written: recordsWritten, by: 'backup' }); } catch { failed += 1; }
    for (const doc of await d.db.select<Doc>(T, `select=id,storage_path,sha256,size_bytes&released_at=not.is.null&deleted_at=is.null&backed_up_at=is.null&order=released_at.asc&limit=${batch}`)) {
      if (!(await alive())) break;
      try {
        const bytes = await d.store.download(d.releasedBucket, doc.storage_path, d.maxBytes);
        if (!bytes || bytes.length !== doc.size_bytes || (await sha256Hex(bytes)) !== doc.sha256) { d.log('backup_source_invalid', { document: doc.id }); failed += 1; continue; }
        await d.backup.put(copyKey(doc.id), await seal(d.backupKey, doc.id, bytes));
        const back = await d.backup.get(copyKey(doc.id)), plain = back ? await unseal(d.backupKey, doc.id, back) : null;
        if (!plain || (await sha256Hex(plain)) !== doc.sha256) { await d.backup.remove(copyKey(doc.id)); d.log('backup_copy_invalid', { document: doc.id }); failed += 1; continue; }
        // Recorded only while the document still exists. If it was erased meanwhile, the copy goes at once.
        if ((await d.db.update(T, `id=eq.${doc.id}&deleted_at=is.null&backed_up_at=is.null`, { backed_up_at: iso(d.nowMs()), backup_verified_at: iso(d.nowMs()) })) === 1) processed += 1;
        else await d.backup.remove(copyKey(doc.id));
      } catch { failed += 1; }
    }
    // Export and inventory of the day, both from the same database snapshot: what a restored system must contain, and
    // what it must never contain again.
    let exported = 0;
    if (await alive()) {
      try {
        const e = await exportRun(b); exported = e.rows; failed += e.failed;
        if (e.export) {
          const t = e.export.tables, day = iso(d.nowMs()).slice(0, 10), name = `inventory/${day}`;
          const documents = (t[T] ?? []).filter((r) => r['backed_up_at'] && !r['deleted_at']).map((r) => ({ id: r['id'], sha256: r['sha256'] }));
          const erasures = (t['careers_erasure_log'] ?? []).map((r) => ({ application_id: r['application_id'], candidate_id: r['candidate_id'], scope: r['scope'], reason: r['reason'], erased_at: r['erased_at'] }));
          await d.backup.put(name, await seal(d.backupKey, name, new TextEncoder().encode(JSON.stringify({ created_at: e.export.created_at, snapshot: e.export.snapshot ?? null, documents, erasures }))));
          const cutoff = iso(d.nowMs() - INVENTORY_DAYS * 86_400_000).slice(0, 10);
          for (const k of await d.backup.list('inventory/')) if (/^inventory\/\d{4}-\d\d-\d\d$/.test(k) && k.slice(10) < cutoff) await d.backup.remove(k);
        }
      } catch { d.log('export_failed'); failed += 1; }
    }
    return { processed, failed, removed: erased.removed, exported, erasure_records_written: recordsWritten, configured: true };
  });
}

// ---- Database export -------------------------------------------------------------------------------------------------
// Every Careers table that holds recruitment data, in dependency order. Not exported: rate-limit counters, upload
// attempts, download grants and the public list (all short-lived or derived), and the run register.
// careers_public_positions is derived (the published copy of active vacancies); it is exported so that a recovery
// restores the public list exactly, without replaying publication.
export const EXPORT_TABLES: ReadonlyArray<[table: string, order: string]> = [
  ['careers_retention_settings', 'id'], ['careers_privacy_notices', 'id'], ['careers_admin_users', 'user_id'], ['careers_clients', 'id'], ['careers_jobs', 'id'], ['careers_job_events', 'id'],
  ['careers_candidates', 'id'], ['careers_applications', 'id'], ['careers_application_documents', 'id'], ['careers_consents', 'id'], ['careers_application_notes', 'id'],
  ['careers_application_events', 'id'], ['careers_data_requests', 'id'], ['careers_erasure_log', 'id'], ['careers_email_outbox', 'id'], ['careers_public_positions', 'slug'],
];
export const EXPORT_FORMAT = 'sync-careers-export/2';   // 2: one database snapshot (Migration F). Format 1 (table by table) is no longer written or accepted.
export const EXPORT_MAX_ROWS = 100_000, EXPORT_MAX_BYTES = 64 * 1024 * 1024;
type Row = Record<string, unknown>;
export interface DbExport { format: string; created_at: string; snapshot?: string; counts: Record<string, number>; tables: Record<string, Row[]>; scrubbed?: { ledger_listed_at: string; records: number } }
export const exportName = (day: string) => `db/${day}`;

async function squeeze(bytes: Uint8Array, mode: 'gzip' | 'gunzip'): Promise<Uint8Array> {
  const stream = new Blob([bytes as BlobPart]).stream().pipeThrough(mode === 'gzip' ? new CompressionStream('gzip') : new DecompressionStream('gzip'));
  return new Uint8Array(await new Response(stream).arrayBuffer());
}
/** Reads every exported table in ONE database statement, therefore from one snapshot: an application, its document,
 *  consents, history and queued emails are either all in the export or all absent, and so is every erasure. There is
 *  no table-by-table fallback: without the snapshot function no export is written, and the run reports the failure. */
export async function readExport(d: Pick<BackupDeps, 'db'>): Promise<DbExport> {
  const raw = await d.db.rpc<{ format?: unknown; created_at?: unknown; snapshot?: unknown; tables?: Record<string, unknown> }>('careers_export_snapshot', {});
  if (!raw || raw.format !== EXPORT_FORMAT || typeof raw.created_at !== 'string' || typeof raw.tables !== 'object' || raw.tables === null) throw new Error('snapshot unreadable');
  const out: DbExport = { format: EXPORT_FORMAT, created_at: raw.created_at, ...(typeof raw.snapshot === 'string' ? { snapshot: raw.snapshot } : {}), counts: {}, tables: {} };
  let total = 0;
  for (const [table] of EXPORT_TABLES) {
    const rows = raw.tables[table]; if (!Array.isArray(rows)) throw new Error('snapshot incomplete');
    out.tables[table] = rows as Row[]; out.counts[table] = rows.length; total += rows.length;
  }
  if (Object.keys(raw.tables).length !== EXPORT_TABLES.length) throw new Error('snapshot has unexpected tables');
  if (total > EXPORT_MAX_ROWS) throw new Error('export too large');
  return out;
}
export async function sealExport(secret: string, name: string, exp: DbExport): Promise<{ sealed: Uint8Array; sha256: string }> {
  const plain = new TextEncoder().encode(JSON.stringify(exp));
  if (plain.length > EXPORT_MAX_BYTES) throw new Error('export too large');
  return { sealed: await seal(secret, name, await squeeze(plain, 'gzip')), sha256: await sha256Hex(plain) };
}
/** null: wrong key, wrong name, damaged or not an export. */
export async function openExport(secret: string, name: string, sealed: Uint8Array): Promise<{ export: DbExport; sha256: string } | null> {
  const packed = await unseal(secret, name, sealed); if (!packed) return null;
  try {
    const plain = await squeeze(packed, 'gunzip'), exp = JSON.parse(new TextDecoder().decode(plain)) as DbExport;
    if (exp?.format !== EXPORT_FORMAT || typeof exp.tables !== 'object' || typeof exp.counts !== 'object') return null;
    return { export: exp, sha256: await sha256Hex(plain) };
  } catch { return null; }
}
/** Structural checks of an export: complete, counted, and internally consistent. An empty list means consistent. */
export function exportProblems(exp: DbExport): string[] {
  const problems: string[] = [], t = exp.tables, ids = (name: string, col = 'id') => new Set((t[name] ?? []).map((r) => r[col]));
  for (const [table] of EXPORT_TABLES) {
    if (!Array.isArray(t[table])) { problems.push(`missing:${table}`); continue; }
    if (exp.counts[table] !== t[table]!.length) problems.push(`count:${table}`);
  }
  if (problems.length) return problems;
  const refs: Array<[table: string, col: string, target: string]> = [
    ['careers_applications', 'job_id', 'careers_jobs'], ['careers_applications', 'candidate_id', 'careers_candidates'], ['careers_application_documents', 'application_id', 'careers_applications'],
    ['careers_consents', 'application_id', 'careers_applications'], ['careers_consents', 'notice_id', 'careers_privacy_notices'], ['careers_application_notes', 'application_id', 'careers_applications'],
    ['careers_application_events', 'application_id', 'careers_applications'], ['careers_email_outbox', 'application_id', 'careers_applications'], ['careers_job_events', 'job_id', 'careers_jobs'],
  ];
  for (const [table, col, target] of refs) { const known = ids(target); const n = t[table]!.filter((r) => r[col] != null && !known.has(r[col])).length; if (n) problems.push(`orphan:${table}.${col}:${n}`); }
  // Every anonymized application is covered by the ledger, has no live document and carries no personal field.
  const ledger = new Set(t['careers_erasure_log']!.filter((e) => e['scope'] === 'anonymized' || e['scope'] === 'full').map((e) => e['application_id']));
  for (const a of t['careers_applications']!) {
    if (!a['anonymized_at']) continue;
    if (!ledger.has(a['id'])) problems.push('anonymized_without_ledger');
    if (APPLICATION_PERSONAL.some((c) => a[c] != null)) problems.push('anonymized_with_personal_data');
    if (t['careers_application_documents']!.some((doc) => doc['application_id'] === a['id'] && !doc['deleted_at'])) problems.push('anonymized_with_live_document');
  }
  return [...new Set(problems)];
}
const APPLICATION_PERSONAL = ['submitted_first_name', 'submitted_last_name', 'submitted_email', 'submitted_email_normalized', 'submitted_phone', 'submitted_location', 'submitted_position', 'submitted_linkedin_url', 'comments'];
const CANDIDATE_PERSONAL = ['first_name', 'last_name', 'email', 'email_normalized', 'phone', 'phone_normalized', 'current_location', 'current_position', 'linkedin_url', 'source_reference', 'retention_exception_note'];
export interface LedgerEntry { application_id: string | null; candidate_id: string | null; scope: string; erased_at: string }
/** The mandatory gate of a database recovery: applies the CURRENT erasure ledger (recoveryLedger: every erasure record
 *  in the backup store) to an OLDER export, so that nobody erased since then is brought back. Pure: returns a new
 *  export; the result must pass exportProblems before it is loaded anywhere. */
export function scrubExport(exp: DbExport, ledger: readonly LedgerEntry[], proof?: Pick<RecoveryLedger, 'listed_at' | 'records'>): { export: DbExport; applications: number; candidates: number } {
  const out: DbExport = JSON.parse(JSON.stringify(exp)), t = out.tables;
  const apps = new Map<string, string>(), people = new Map<string, string>();
  for (const e of ledger) {
    if (e.scope !== 'anonymized' && e.scope !== 'full') continue;
    if (e.application_id) apps.set(e.application_id, e.erased_at);
    if (e.scope === 'full' && e.candidate_id) people.set(e.candidate_id, e.erased_at);
  }
  // An application still linked to a person who was erased completely is erased with that person.
  for (const a of t['careers_applications'] ?? []) { const at = a['candidate_id'] ? people.get(String(a['candidate_id'])) : undefined; if (at && !apps.has(String(a['id']))) apps.set(String(a['id']), at); }
  let applications = 0, candidates = 0;
  for (const a of t['careers_applications'] ?? []) {
    const at = apps.get(String(a['id'])); if (!at) continue;
    if (!a['anonymized_at']) applications += 1;
    for (const c of APPLICATION_PERSONAL) a[c] = null;
    a['candidate_id'] = null; a['matched_candidate_id'] = null; a['repeat_of'] = null; a['match_status'] = 'new'; a['anonymized_at'] ??= at;
  }
  for (const a of t['careers_applications'] ?? []) if (a['repeat_of'] && apps.has(String(a['repeat_of']))) a['repeat_of'] = null;
  // The person follows the application, by the rule of the live system (erasure.ts, eraseCandidate): anonymized once
  // no other application and no merged record still describes them, unless Hired or under Legal hold.
  const followed: LedgerEntry[] = [];
  for (const e of ledger) {
    if (e.scope !== 'anonymized' || !e.candidate_id || people.has(e.candidate_id)) continue;
    const c = (t['careers_candidates'] ?? []).find((x) => x['id'] === e.candidate_id);
    if (!c || c['anonymized_at'] || c['retention_class'] === 'hired' || c['retention_class'] === 'legal_hold') continue;
    if ((t['careers_applications'] ?? []).some((x) => x['candidate_id'] === e.candidate_id && !x['anonymized_at']) || (t['careers_candidates'] ?? []).some((x) => x['merged_into'] === e.candidate_id && !x['anonymized_at'])) continue;
    people.set(e.candidate_id, e.erased_at); followed.push({ application_id: null, candidate_id: e.candidate_id, scope: 'full', erased_at: e.erased_at, ...((e as unknown as Row)['reason'] ? { reason: (e as unknown as Row)['reason'] } : {}) } as LedgerEntry);
  }
  for (const doc of t['careers_application_documents'] ?? []) if (apps.has(String(doc['application_id']))) { doc['original_filename'] = '[redacted]'; doc['deleted_at'] ??= apps.get(String(doc['application_id'])); }
  for (const n of t['careers_application_notes'] ?? []) if (apps.has(String(n['application_id']))) n['body'] = '[redacted]';
  t['careers_email_outbox'] = (t['careers_email_outbox'] ?? []).filter((o) => !apps.has(String(o['application_id'])));
  for (const c of t['careers_candidates'] ?? []) {
    const at = people.get(String(c['id'])); if (!at) continue;
    if (!c['anonymized_at']) candidates += 1;
    for (const col of CANDIDATE_PERSONAL) c[col] = null;
    c['merged_into'] = null; c['talent_pool'] = false; c['anonymized_at'] ??= at;
  }
  // A suggestion that pointed at an erased person lapses; identifiers in consents and history stay, as in the live system.
  for (const a of t['careers_applications'] ?? []) if (a['matched_candidate_id'] && people.has(String(a['matched_candidate_id']))) { a['matched_candidate_id'] = null; if (a['match_status'] === 'suggested') a['match_status'] = 'rejected'; }
  // The ledger itself is carried forward complete: the restored system must know every erasure.
  const have = new Set((t['careers_erasure_log'] ?? []).map((e) => `${e['application_id']}|${e['candidate_id']}|${e['scope']}`));
  for (const e of [...ledger, ...followed]) if (!have.has(`${e.application_id}|${e.candidate_id}|${e.scope}`)) (t['careers_erasure_log'] ??= []).push({ id: crypto.randomUUID(), candidate_id: e.candidate_id, application_id: e.application_id, scope: e.scope, reason: (e as unknown as Row)['reason'] ?? 'manual', erased_at: e.erased_at, erased_by: null });   // a complete row, as the table holds it
  for (const [table] of EXPORT_TABLES) out.counts[table] = (t[table] ?? []).length;
  if (proof) out.scrubbed = { ledger_listed_at: proof.listed_at, records: proof.records }; else delete out.scrubbed;   // only an export scrubbed with a complete ledger may be loaded
  return { export: out, applications, candidates };
}
/** Live reconciliation of the erasure ledger: everything the ledger says is erased really is. An empty list means consistent. */
export async function ledgerProblems(d: Pick<BackupDeps, 'db'>): Promise<string[]> {
  const problems: string[] = [];
  const entries = await d.db.select<LedgerEntry>('careers_erasure_log', `select=application_id,candidate_id,scope,erased_at&scope=in.(anonymized,full)&order=erased_at.desc&limit=5000`);
  const apps = [...new Set(entries.map((e) => e.application_id).filter((x): x is string => !!x))], people = [...new Set(entries.filter((e) => e.scope === 'full').map((e) => e.candidate_id).filter((x): x is string => !!x))];
  for (let i = 0; i < apps.length; i += 100) {
    const part = apps.slice(i, i + 100).join(',');
    if ((await d.db.select('careers_applications', `select=id&id=in.(${part})&anonymized_at=is.null&limit=1`)).length) problems.push('ledger_application_not_anonymized');
    if ((await d.db.select(T, `select=id&application_id=in.(${part})&deleted_at=is.null&limit=1`)).length) problems.push('ledger_document_not_deleted');
    if ((await d.db.select(T, `select=id&application_id=in.(${part})&backed_up_at=not.is.null&backup_removed_at=is.null&limit=1`)).length) problems.push('ledger_backup_copy_not_removed');
  }
  for (let i = 0; i < people.length; i += 100) if ((await d.db.select('careers_candidates', `select=id&id=in.(${people.slice(i, i + 100).join(',')})&anonymized_at=is.null&limit=1`)).length) problems.push('ledger_candidate_not_anonymized');
  return [...new Set(problems)];
}
/** Daily: one encrypted export, read back and compared before it counts; exports older than 35 days are removed. */
async function exportRun(d: BackupDeps & { backup: BackupStore }): Promise<{ rows: number; failed: number; export: DbExport | null }> {
  const day = iso(d.nowMs()).slice(0, 10), name = exportName(day);
  const exp = await readExport(d), problems = exportProblems(exp);
  // One snapshot cannot be half-written, so a problem here is a defect in the records themselves. The export is still
  // stored (it is the state of the day) and the run is reported as failed.
  if (problems.length) d.log('export_inconsistent', { problems: problems.slice(0, 10).join(',') });
  const { sealed, sha256 } = await sealExport(d.backupKey, name, exp);
  await d.backup.put(name, sealed);
  const back = await d.backup.get(name), opened = back ? await openExport(d.backupKey, name, back) : null;
  if (!opened || opened.sha256 !== sha256) { await d.backup.remove(name); d.log('export_copy_invalid'); return { rows: 0, failed: 1, export: null }; }
  const cutoff = iso(d.nowMs() - INVENTORY_DAYS * 86_400_000).slice(0, 10);
  for (const k of await d.backup.list('db/')) if (/^db\/\d{4}-\d\d-\d\d$/.test(k) && k.slice(3) < cutoff) await d.backup.remove(k);
  const rows = Object.values(exp.counts).reduce((a, b) => a + b, 0);
  d.log('export_stored', { day, rows, bytes: sealed.length });
  return { rows, failed: problems.length ? 1 : 0, export: exp };
}

// ---- Durable erasure records -----------------------------------------------------------------------------------------
// One small encrypted object per erasure, written to the backup store BEFORE the database is changed (erasure.ts,
// step 0), under a name the lifecycle rules of the store do not expire. Identifiers, scope, reason and time only:
// the same content as a row of the erasure ledger. Purpose: an erasure that happens after the last export must
// survive the loss of the database. Consequence of the order: a record can exist for an erasure that did not
// complete; a recovery then anonymizes that application as well, which is the safe direction (its erasure had been
// ordered and its files were being deleted).
// A person's complete erasure is named by the person; everything else by the application. A ledger row that names
// neither in that way (possible in old data only) erases nothing in a recovery and has no record: null.
export const recordKey = (e: { application_id?: unknown; candidate_id?: unknown; scope?: unknown }): string | null =>
  (e.scope === 'full' && e.candidate_id ? `erasure/c/${e.candidate_id}` : (e.scope === 'full' || e.scope === 'anonymized') && e.application_id ? `erasure/a/${e.application_id}` : null);
const RECORD_KEY = /^erasure\/(a|c)\/([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})$/;
async function putRecord(b: BackupStore, secret: string, e: ErasureRecord, writtenLateAt?: string): Promise<void> {
  const name = recordKey(e); if (!name || !RECORD_KEY.test(name)) throw new Error('erasure record without identifier');
  // written_late_at: only on a record written after its erasure (an erasure during a backup outage): the audit trail of the gap.
  const body = new TextEncoder().encode(JSON.stringify({ v: 1, application_id: e.application_id, candidate_id: e.candidate_id, scope: e.scope, reason: e.reason, erased_at: e.erased_at, ...(writtenLateAt ? { written_late_at: writtenLateAt } : {}) }));
  await b.put(name, await seal(secret, name, body));
  const back = await b.get(name), plain = back ? await unseal(secret, name, back) : null;   // read back: counted only when the store returns it intact
  if (!plain || plain.length !== body.length || !plain.every((x, i) => x === body[i])) throw new Error('erasure record not confirmed');
}
export const erasureRecords = (b: BackupStore | null, secret: string): ErasureRecords | null => (b ? { record: (e) => putRecord(b, secret, e) } : null);

export class LedgerIncomplete extends Error {}
/** emergency: the operator's statement about erasure notices in the team mailbox (erasures made during a backup outage,
 *  notice.ts). "none_received": the mailbox was searched and holds none. Without that statement there is no ledger. */
export interface RecoveryLedger { format: 'sync-careers-ledger/2'; complete: true; listed_at: string; for_export: string; records: number; erasures: LedgerEntry[]; emergency: { declared: 'none_received' | 'supplied'; notices: number; added: number } }

/** The erasure ledger for a recovery, read from the backup store alone (the database may be gone). Complete or nothing:
 *  it throws LedgerIncomplete when the store cannot list or return a record, when a record does not open with the key
 *  or does not match its name, when the listing changes while it is read, and when the export to be restored knows an
 *  erasure for which the store holds no record (which proves that records are missing). */
export async function recoveryLedger(b: BackupStore, secret: string, exp: DbExport, emergency: 'none_received' | ReadonlyArray<LedgerEntry>, nowMs: () => number = Date.now): Promise<RecoveryLedger> {
  const no = (why: string): never => { throw new LedgerIncomplete(why); };
  const listing = async () => { try { return (await b.list('erasure/')).sort(); } catch { return no('the backup store did not list the erasure records'); } };
  const keys = await listing(), erasures: LedgerEntry[] = [], have = new Set<string>();
  for (const k of keys) {
    const m = RECORD_KEY.exec(k); if (!m) no('an object under erasure/ is not an erasure record');
    let sealed: Uint8Array | null = null; try { sealed = await b.get(k); } catch { no('the backup store did not return an erasure record'); }
    const plain = sealed ? await unseal(secret, k, sealed) : null; if (!plain) no('an erasure record is missing, damaged or was written with another key');
    let e: Record<string, unknown> = {}; try { e = JSON.parse(new TextDecoder().decode(plain!)); } catch { no('an erasure record is unreadable'); }
    const scope = e['scope'] === 'full' ? 'full' : 'anonymized';
    if (e['v'] !== 1 || recordKey(e) !== k || typeof e['erased_at'] !== 'string' || !Number.isFinite(Date.parse(e['erased_at'] as string))) no('an erasure record does not match its name');
    erasures.push({ application_id: (e['application_id'] as string | null) ?? null, candidate_id: (e['candidate_id'] as string | null) ?? null, scope, erased_at: e['erased_at'] as string, ...(typeof e['reason'] === 'string' ? { reason: e['reason'] } : {}) } as LedgerEntry);
    have.add(k);
  }
  if ((await listing()).join('\n') !== keys.join('\n')) no('the erasure records changed while they were read: repeat');
  if (!Array.isArray(exp.tables?.['careers_erasure_log'])) no('the export has no erasure ledger to compare with');
  for (const row of exp.tables['careers_erasure_log']!) {
    const name = recordKey(row); if (!name) continue;
    if (!have.has(name)) no('the export knows an erasure that has no record in the backup store: the records are not complete');
  }
  // Erasures made during a backup outage: known only from their notices until the store has the record. Applied like
  // records. A notice whose record is in the store meanwhile adds nothing.
  if (emergency !== 'none_received' && !Array.isArray(emergency)) no('no statement about emergency erasure notices');
  let added = 0;
  if (emergency !== 'none_received') for (const e of emergency) {
    const name = recordKey(e); if (!name || !RECORD_KEY.test(name) || !Number.isFinite(Date.parse(e.erased_at))) no('an erasure notice names nothing to erase');
    if (have.has(name!)) continue;
    erasures.push(e); have.add(name!); added += 1;
  }
  return { format: 'sync-careers-ledger/2', complete: true, listed_at: iso(nowMs()), for_export: exp.created_at, records: erasures.length, erasures,
    emergency: { declared: emergency === 'none_received' ? 'none_received' : 'supplied', notices: emergency === 'none_received' ? 0 : emergency.length, added } };
}
/** Why an export may not be loaded with this ledger (empty: it may). Used by the recovery tool before and after scrubbing. */
export function recoveryProblems(exp: DbExport, ledger: unknown): string[] {
  const l = ledger as Partial<RecoveryLedger> | null, problems: string[] = [];
  if (!l || l.format !== 'sync-careers-ledger/2' || l.complete !== true || !Array.isArray(l.erasures) || typeof l.listed_at !== 'string') return ['the ledger file was not produced by the "ledger" command, or is not complete'];
  const em = l.emergency;
  if (!em || (em.declared !== 'none_received' && em.declared !== 'supplied') || !Number.isInteger(em.notices) || (em.declared === 'none_received') !== (em.notices === 0)) return ['the ledger carries no statement about emergency erasure notices'];
  if (l.records !== l.erasures.length) problems.push('the ledger file was altered');
  if (l.for_export !== exp.created_at) problems.push('the ledger was built for another export');
  if (!(Date.parse(l.listed_at) >= Date.parse(exp.created_at))) problems.push('the ledger is older than the export');
  return problems;
}

const LEDGER = 'select=application_id,candidate_id,scope,reason,erased_at&scope=in.(anonymized,full)&order=erased_at.desc&limit=5000';
/** Writes the durable record of every erasure the database knows and the store does not hold (an erasure made during a
 *  backup outage with the Admin's acknowledgement, or a record the store lost). Returns how many were written. */
async function rewriteErasureRecords(d: Pick<BackupDeps, 'db' | 'backupKey' | 'nowMs'> & { backup: BackupStore }): Promise<number> {
  const stored = new Set(await d.backup.list('erasure/')); let rewritten = 0;
  for (const e of await d.db.select<ErasureRecord>('careers_erasure_log', LEDGER)) {
    const name = recordKey(e); if (!name || stored.has(name)) continue;
    await putRecord(d.backup, d.backupKey, e, iso(d.nowMs())); stored.add(name); rewritten += 1;
  }
  return rewritten;
}
/** When the last backup run that completed the erasure records began: every erasure up to then has its record. */
async function recordsConfirmedAt(d: Pick<BackupDeps, 'db'>): Promise<string | null> {
  return (await d.db.select<{ started_at: string }>('careers_job_runs', 'select=started_at&job=in.(cv_backup,backup_verify)&status=eq.succeeded&order=started_at.desc&limit=1'))[0]?.started_at ?? null;
}
/** Called by EVERY maintenance trigger, before the scheduled processes: an erasure made during a backup outage gets its
 *  record as soon as the store answers, not with the next daily backup. Costs one database query while nothing is
 *  outstanding; the store is asked only when an erasure is newer than the last completed backup run. Not a process of
 *  its own in the run register: it is idempotent, logged, and reported in the answer of the trigger. */
export async function reconcileErasureRecords(d: BackupDeps): Promise<{ state: 'idle' | 'complete' | 'written' | 'unavailable'; written: number }> {
  if (!d.backup) return { state: 'idle', written: 0 };   // no store: the backup processes report that failure
  const since = await recordsConfirmedAt(d);
  if (!(await d.db.select('careers_erasure_log', `select=id&scope=in.(anonymized,full)${since ? `&erased_at=gt.${encodeURIComponent(since)}` : ''}&limit=1`)).length) return { state: 'idle', written: 0 };
  try {
    const written = await rewriteErasureRecords({ ...d, backup: d.backup });
    if (written) d.log('erasure_records_completed', { written, by: 'trigger' });
    return { state: written ? 'written' : 'complete', written };
  } catch { d.log('erasure_records_unavailable'); return { state: 'unavailable', written: 0 }; }
}
export interface PendingErasure { application_id: string | null; scope: string; reason: string; erased_at: string }
/** For the Admin: which erasures have no record in the backup store. Exact while the store answers ("store"). While it
 *  does not, every erasure since the last completed backup run is listed as unconfirmed ("last_backup"): the list can
 *  then contain erasures whose record exists, never miss one that lacks it. Identifiers only. */
export async function erasureRecordStatus(d: Pick<BackupDeps, 'db' | 'backup'>): Promise<{ store: 'available' | 'unavailable'; basis: 'store' | 'last_backup'; confirmed_until: string | null; ledger: number; pending: PendingErasure[] }> {
  const ledger = await d.db.select<ErasureRecord>('careers_erasure_log', LEDGER), named = ledger.filter((e) => recordKey(e));
  const brief = (e: ErasureRecord): PendingErasure => ({ application_id: e.application_id, scope: e.scope, reason: e.reason, erased_at: e.erased_at });
  const until = await recordsConfirmedAt(d);
  try {
    if (!d.backup) throw new Error('no backup store');
    const stored = new Set(await d.backup.list('erasure/'));
    return { store: 'available', basis: 'store', confirmed_until: until, ledger: named.length, pending: named.filter((e) => !stored.has(recordKey(e)!)).map(brief) };
  } catch { return { store: 'unavailable', basis: 'last_backup', confirmed_until: until, ledger: named.length, pending: named.filter((e) => !until || Date.parse(e.erased_at) > Date.parse(until)).map(brief) }; }
}

/** Weekly: every copy is read back, decrypted and compared with the document's checksum; copies nothing accounts for are removed. */

export function verifyBackups(d: BackupDeps, batch = 40): Promise<RunResult> {
  return lockedRun(d, 'backup_verify', 180, async (alive) => {
    if (!d.backup) return unavailable(d);   // a failed run with its reason in the register, never a success
    const b = { ...d, backup: d.backup };
    const erased = await removeErased(b, alive); let processed = 0, failed = erased.failed, removed = erased.removed;
    for (const doc of await d.db.select<{ id: string; sha256: string }>(T, `select=id,sha256&backed_up_at=not.is.null&deleted_at=is.null&order=backup_verified_at.asc.nullsfirst&limit=${batch}`)) {
      if (!(await alive())) break;
      try {
        const copy = await d.backup.get(copyKey(doc.id)), plain = copy ? await unseal(d.backupKey, doc.id, copy) : null;
        if (plain && (await sha256Hex(plain)) === doc.sha256) { processed += await d.db.update(T, `id=eq.${doc.id}&deleted_at=is.null`, { backup_verified_at: iso(d.nowMs()) }); continue; }
        // Missing or damaged: recorded as not backed up, so the next daily run copies the document again.
        d.log('backup_copy_invalid', { document: doc.id, missing: !copy }); failed += 1;
        await d.backup.remove(copyKey(doc.id));
        await d.db.update(T, `id=eq.${doc.id}`, { backed_up_at: null, backup_verified_at: null });
      } catch { failed += 1; }
    }
    // Reconciliation: a copy whose document is unknown, deleted or not recorded as backed up has no reason to exist.
    try {
      for (const k of await d.backup.list('cv/')) {
        if (!(await alive())) break;
        const id = k.slice(3);
        const known = UUID.test(id) ? (await d.db.select<{ deleted_at: string | null; backed_up_at: string | null }>(T, `select=deleted_at,backed_up_at&id=eq.${id}`))[0] : undefined;
        if (known && !known.deleted_at && known.backed_up_at) continue;
        await d.backup.remove(k); removed += 1; d.log('backup_copy_removed', { key: UUID.test(id) ? id : 'unrecognized' });
      }
    } catch { failed += 1; }
    // The newest database export must open with the key and be internally consistent; one must exist from the last two days.
    let exportDay: string | null = null;
    try {
      const days = (await d.backup.list('db/')).filter((k) => /^db\/\d{4}-\d\d-\d\d$/.test(k)).sort();
      const newest = days[days.length - 1];
      if (!newest || newest.slice(3) < iso(d.nowMs() - 2 * 86_400_000).slice(0, 10)) { d.log('export_missing'); failed += 1; }
      else {
        const sealed = await d.backup.get(newest), opened = sealed ? await openExport(d.backupKey, newest, sealed) : null;
        const problems = opened ? exportProblems(opened.export) : ['unreadable'];
        if (problems.length) { d.log('export_invalid', { day: newest.slice(3), problems: problems.slice(0, 10).join(',') }); failed += 1; } else exportDay = newest.slice(3);
      }
    } catch { failed += 1; }
    // Every erasure the database knows has its record in the store (it is written first; a missing one means the store
    // lost it or an erasure ran while no store was configured). Rewritten at once, and reported.
    let rewritten = 0;
    try { rewritten = await rewriteErasureRecords(b); if (rewritten) { d.log('erasure_record_missing', { rewritten }); failed += 1; } } catch { failed += 1; }
    // Erasure ledger against the live records.
    try { const problems = await ledgerProblems(d); if (problems.length) { d.log('erasure_ledger_inconsistent', { problems: problems.join(',') }); failed += 1; } } catch { failed += 1; }
    return { processed, failed, removed, export_verified: exportDay, erasure_records_rewritten: rewritten, configured: true };
  });
}

/** Recovery of one lost file from its copy. Refused for a deleted document and for an anonymized application. */
export async function restoreDocument(d: BackupDeps, documentId: string): Promise<'restored' | 'present' | 'refused' | 'copy_invalid' | 'not_configured'> {
  if (!d.backup) return 'not_configured';
  if (!UUID.test(documentId)) return 'refused';
  const doc = (await d.db.select<Doc & { application: { anonymized_at: string | null } | null }>(T,
    `select=id,storage_path,sha256,size_bytes,application:careers_applications(anonymized_at)&id=eq.${documentId}&released_at=not.is.null&deleted_at=is.null&backed_up_at=not.is.null`))[0];
  if (!doc || !doc.application || doc.application.anonymized_at) return 'refused';
  if (await d.store.exists(d.releasedBucket, doc.storage_path)) return 'present';
  const copy = await d.backup.get(copyKey(doc.id)), plain = copy ? await unseal(d.backupKey, doc.id, copy) : null;
  if (!plain || plain.length !== doc.size_bytes || (await sha256Hex(plain)) !== doc.sha256) return 'copy_invalid';
  // Checked again immediately before writing: an erasure that began meanwhile wins.
  if (!(await d.db.select(T, `select=id&id=eq.${doc.id}&deleted_at=is.null`)).length) return 'refused';
  await d.store.put(d.releasedBucket, doc.storage_path, plain);
  if (!(await d.db.select(T, `select=id&id=eq.${doc.id}&deleted_at=is.null`)).length) { await d.store.remove(d.releasedBucket, [doc.storage_path]); return 'refused'; }
  d.log('document_restored', { document: doc.id });
  return 'restored';
}
