// Independent, encrypted copies of released CVs outside the main storage (Cloudflare R2 through its S3 interface).
// One copy per document, written once (a CV never changes), encrypted here with a key that the backup store never
// sees. A copy lives exactly as long as its document: erasure removes it, and a restore refuses every document that
// is deleted or whose application is anonymized, so a backup can never bring an erased person back. Each daily run
// also writes an encrypted inventory (document ids, checksums and the erasure ledger: identifiers only); inventories
// are kept 35 days.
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
    return { processed, failed, removed: erased.removed, configured: true };
  });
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
    return { processed, failed, removed, configured: true };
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
