// Independent, encrypted copies of released CVs outside the main storage (Cloudflare R2 through its S3 interface).
// One copy per document, written once (a CV never changes), encrypted here with a key that the backup store never
// sees. A copy lives exactly as long as its document: erasure removes it, and a restore refuses every document that
// is deleted or whose application is anonymized, so a backup can never bring an erased person back. Each daily run
// also writes an encrypted inventory (document ids, checksums and the erasure ledger: identifiers only) and an
// encrypted export of the Careers tables; both are dated and kept 35 days. A dated export can contain the data of a
// person erased after it was taken: it is never restored without applying the current erasure ledger first
// (scrubExport), and it expires by itself.
import { lockedRun, type RunDeps, type RunResult } from './housekeeping.ts';
import { sha256Hex, type FileStore } from './ports.ts';

export interface BackupStore {
  put(key: string, bytes: Uint8Array): Promise<void>;
  get(key: string): Promise<Uint8Array | null>;          // null: no such object; throws when the store cannot answer
  remove(key: string): Promise<void>;                    // a missing object is not an error
  list(prefix: string): Promise<string[]>;
}
export interface BackupDeps extends RunDeps { store: FileStore; releasedBucket: string; maxBytes: number; backup: BackupStore | null; backupKey: string }

export const INVENTORY_DAYS = 35;
const T = 'careers_application_documents';
const MAGIC = new Uint8Array([0x53, 0x43, 0x42, 0x31]);   // "SCB1"
const iso = (ms: number) => new Date(ms).toISOString();
export const copyKey = (documentId: string) => `cv/${documentId}`;
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;

async function key(secret: string): Promise<CryptoKey> {
  let raw: Uint8Array;
  try { raw = Uint8Array.from(atob(secret.trim()), (c) => c.charCodeAt(0)); } catch { throw new Error('backup key unreadable'); }
  if (raw.length !== 32) throw new Error('backup key must be 32 bytes');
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
    if (!d.backup) return { processed: 0, failed: 0, configured: false };
    const b = { ...d, backup: d.backup };
    const erased = await removeErased(b, alive); let processed = 0, failed = erased.failed;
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
    // Inventory of the day: what a restored system must contain, and what it must never contain again.
    if (await alive()) {
      try {
        const documents = await d.db.select<{ id: string; sha256: string }>(T, `select=id,sha256&backed_up_at=not.is.null&deleted_at=is.null&limit=10000`);
        const erasures = await d.db.select('careers_erasure_log', `select=application_id,candidate_id,scope,reason,erased_at&order=erased_at.asc&limit=10000`);
        const day = iso(d.nowMs()).slice(0, 10), name = `inventory/${day}`;
        await d.backup.put(name, await seal(d.backupKey, name, new TextEncoder().encode(JSON.stringify({ created_at: iso(d.nowMs()), documents, erasures }))));
        const cutoff = iso(d.nowMs() - INVENTORY_DAYS * 86_400_000).slice(0, 10);
        for (const k of await d.backup.list('inventory/')) if (/^inventory\/\d{4}-\d\d-\d\d$/.test(k) && k.slice(10) < cutoff) await d.backup.remove(k);
      } catch { d.log('backup_inventory_failed'); failed += 1; }
    }
    let exported = 0;
    if (await alive()) { try { const e = await exportRun(b, alive); exported = e.rows; failed += e.failed; } catch { d.log('export_failed'); failed += 1; } }
    return { processed, failed, removed: erased.removed, exported, configured: true };
  });
}

// ---- Database export -------------------------------------------------------------------------------------------------
// Every Careers table that holds recruitment data, in dependency order. Not exported: rate-limit counters, upload
// attempts, download grants and the public list (all short-lived or derived), and the run register.
export const EXPORT_TABLES: ReadonlyArray<[table: string, order: string]> = [
  ['careers_retention_settings', 'id'], ['careers_privacy_notices', 'id'], ['careers_admin_users', 'user_id'], ['careers_clients', 'id'], ['careers_jobs', 'id'], ['careers_job_events', 'id'],
  ['careers_candidates', 'id'], ['careers_applications', 'id'], ['careers_application_documents', 'id'], ['careers_consents', 'id'], ['careers_application_notes', 'id'],
  ['careers_application_events', 'id'], ['careers_data_requests', 'id'], ['careers_erasure_log', 'id'], ['careers_email_outbox', 'id'],
];
export const EXPORT_FORMAT = 'sync-careers-export/1';
export const EXPORT_PAGE = 1000, EXPORT_MAX_ROWS = 100_000, EXPORT_MAX_BYTES = 64 * 1024 * 1024;
type Row = Record<string, unknown>;
export interface DbExport { format: string; created_at: string; counts: Record<string, number>; tables: Record<string, Row[]> }
export const exportName = (day: string) => `db/${day}`;

async function squeeze(bytes: Uint8Array, mode: 'gzip' | 'gunzip'): Promise<Uint8Array> {
  const stream = new Blob([bytes as BlobPart]).stream().pipeThrough(mode === 'gzip' ? new CompressionStream('gzip') : new DecompressionStream('gzip'));
  return new Uint8Array(await new Response(stream).arrayBuffer());
}
/** Reads every exported table completely (keyset pages). Throws if a table is larger than the limit: a partial export is never stored. */
export async function readExport(d: Pick<BackupDeps, 'db' | 'nowMs'>, alive: () => Promise<boolean> = async () => true): Promise<DbExport> {
  const out: DbExport = { format: EXPORT_FORMAT, created_at: iso(d.nowMs()), counts: {}, tables: {} };
  for (const [table, order] of EXPORT_TABLES) {
    const rows: Row[] = []; let after: string | null = null;
    for (;;) {
      if (!(await alive())) throw new Error('export interrupted');
      const page: Row[] = await d.db.select<Row>(table, `select=*&order=${order}.asc&limit=${EXPORT_PAGE}${after === null ? '' : `&${order}=gt.${encodeURIComponent(after)}`}`);
      rows.push(...page);
      if (page.length < EXPORT_PAGE) break;
      if (rows.length >= EXPORT_MAX_ROWS) throw new Error('export too large');
      after = String(page[page.length - 1]![order]);
    }
    out.tables[table] = rows; out.counts[table] = rows.length;
  }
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
/** The mandatory gate of a database recovery: applies the CURRENT erasure ledger (from the live database or from the
 *  newest inventory in the backup store) to an OLDER export, so that nobody erased since then is brought back. Pure:
 *  returns a new export; the result must pass exportProblems before it is loaded anywhere. */
export function scrubExport(exp: DbExport, ledger: readonly LedgerEntry[]): { export: DbExport; applications: number; candidates: number } {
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
  for (const e of ledger) if (!have.has(`${e.application_id}|${e.candidate_id}|${e.scope}`)) (t['careers_erasure_log'] ??= []).push({ ...e, reason: (e as unknown as Row)['reason'] ?? 'manual' });
  for (const [table] of EXPORT_TABLES) out.counts[table] = (t[table] ?? []).length;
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
async function exportRun(d: BackupDeps & { backup: BackupStore }, alive: () => Promise<boolean>): Promise<{ rows: number; failed: number }> {
  const day = iso(d.nowMs()).slice(0, 10), name = exportName(day);
  const exp = await readExport(d, alive), problems = exportProblems(exp);
  if (problems.length) d.log('export_inconsistent', { problems: problems.slice(0, 10).join(',') });   // stored all the same: it is the state of the day; reported as a failure
  const { sealed, sha256 } = await sealExport(d.backupKey, name, exp);
  await d.backup.put(name, sealed);
  const back = await d.backup.get(name), opened = back ? await openExport(d.backupKey, name, back) : null;
  if (!opened || opened.sha256 !== sha256) { await d.backup.remove(name); d.log('export_copy_invalid'); return { rows: 0, failed: 1 }; }
  const cutoff = iso(d.nowMs() - INVENTORY_DAYS * 86_400_000).slice(0, 10);
  for (const k of await d.backup.list('db/')) if (/^db\/\d{4}-\d\d-\d\d$/.test(k) && k.slice(3) < cutoff) await d.backup.remove(k);
  d.log('export_stored', { day, rows: Object.values(exp.counts).reduce((a, b) => a + b, 0), bytes: sealed.length });
  return { rows: Object.values(exp.counts).reduce((a, b) => a + b, 0), failed: problems.length ? 1 : 0 };
}

/** Weekly: every copy is read back, decrypted and compared with the document's checksum; copies nothing accounts for are removed. */
export function verifyBackups(d: BackupDeps, batch = 40): Promise<RunResult> {
  return lockedRun(d, 'backup_verify', 180, async (alive) => {
    if (!d.backup) return { processed: 0, failed: 0, configured: false };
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
    // Erasure ledger against the live records.
    try { const problems = await ledgerProblems(d); if (problems.length) { d.log('erasure_ledger_inconsistent', { problems: problems.join(',') }); failed += 1; } } catch { failed += 1; }
    return { processed, failed, removed, export_verified: exportDay, configured: true };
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
