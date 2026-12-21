// Storage reconciliation: every stored object must be accounted for by a record, and every record by an object.
//   Removed: an object whose document is deleted; a quarantine object whose document was released (the released copy
//   is confirmed first); an object in the staff bucket whose document is not released (unless a release is in progress);
//   an object no document and no recent upload attempt knows.
//   Reported, never repaired here: a document whose file is missing (recovery is a deliberate step, from the backup).
import type { Db, FileStore, Log } from './ports.ts';
import { ABANDONED_AFTER_MINUTES } from './housekeeping.ts';

export interface ReconcileDeps { db: Db; store: FileStore; quarantineBucket: string; releasedBucket: string; log: Log; nowMs(): number }
export const MAX_OBJECTS_PER_RUN = 1000;
const PATH = /^[0-9a-f-]{36}\/[0-9a-f-]{36}$/;
interface Doc { id: string; bucket: string; released_at: string | null; deleted_at: string | null; scan_locked_until: string | null }

export async function reconcileStorage(d: ReconcileDeps, alive: () => Promise<boolean> = async () => true): Promise<{ objects: number; removed: number; missing: number; failed: number; complete: boolean }> {
  let objects = 0, removed = 0, failed = 0, complete = true; const seen = new Set<string>();
  const drop = async (bucket: string, path: string, why: string) => { await d.store.remove(bucket, [path]); removed += 1; d.log('storage_object_removed', { bucket, why }); };
  for (const bucket of [d.quarantineBucket, d.releasedBucket]) {
    for (const folder of await d.store.list(bucket, '')) {
      for (const name of await d.store.list(bucket, folder)) {
        if (objects >= MAX_OBJECTS_PER_RUN || !(await alive())) { complete = false; break; }
        objects += 1; const path = `${folder}/${name}`; seen.add(`${bucket}/${path}`);
        try {
          if (!PATH.test(path)) { await drop(bucket, path, 'unrecognized'); continue; }
          const doc = (await d.db.select<Doc>('careers_application_documents', `select=id,bucket,released_at,deleted_at,scan_locked_until&storage_path=eq.${folder}%2F${name}`))[0];
          if (doc?.deleted_at) { await drop(bucket, path, 'document_deleted'); continue; }
          if (bucket === d.quarantineBucket) {
            if (doc) { if (doc.released_at && (await d.store.exists(d.releasedBucket, path))) await drop(bucket, path, 'already_released'); continue; }
            // No document: an upload in progress keeps its place until its signed address can no longer be used.
            const recent = await d.db.select('careers_upload_intents', `select=id&storage_path=eq.${folder}%2F${name}&created_at=gt.${new Date(d.nowMs() - ABANDONED_AFTER_MINUTES * 60_000).toISOString()}&limit=1`);
            if (!recent.length) await drop(bucket, path, 'no_record');
          } else if (!doc) await drop(bucket, path, 'no_record');
          else if (!doc.released_at && !(doc.scan_locked_until && Date.parse(doc.scan_locked_until) > d.nowMs())) await drop(bucket, path, 'not_released');
        } catch { failed += 1; }
      }
      if (!complete) break;
    }
  }
  // Records without a file. Only meaningful when every object was seen.
  let missing = 0;
  if (complete) {
    for (const doc of await d.db.select<{ id: string; bucket: string; storage_path: string }>('careers_application_documents', 'select=id,bucket,storage_path&deleted_at=is.null&limit=5000')) {
      if (seen.has(`${doc.bucket}/${doc.storage_path}`)) continue;
      missing += 1; d.log('document_file_missing', { document: doc.id, bucket: doc.bucket });
    }
  }
  return { objects, removed, missing, failed, complete };
}
