// Wiring shared by the functions: environment, database, file storage, backup store and mailer. Deno only; the
// isolated tests never import this file and supply their own stand-ins for everything it creates.
import { createClient } from 'npm:@supabase/supabase-js@2.119.0';
import { backupCopies, backupSetup, erasureRecords, type BackupStore } from './backup.ts';
import { defaults } from './config.ts';
import { emailSetup, resendEvents, resendMailer, type EmailConfig, type Mailer } from './email.ts';
import { erasureNotice } from './notice.ts';
import type { MaintenanceDeps } from './maintenance.ts';
import { restDb, type FileStore } from './ports.ts';
import { r2Store } from './s3.ts';
import { STORE_TIMEOUT_MS } from './scanner.ts';

export const env = (k: string) => Deno.env.get(k) ?? '';
export const list = (k: string) => env(k).split(',').map((s) => s.trim().toLowerCase()).filter(Boolean);
export const url = env('SUPABASE_URL').replace(/\/+$/, ''), serviceKey = env('SUPABASE_SERVICE_ROLE_KEY');
export const log = (event: string, fields?: Record<string, unknown>) => console.log(JSON.stringify({ event, ...fields }));   // identifiers and codes only
const storage = createClient(url, serviceKey, { auth: { persistSession: false, autoRefreshToken: false } }).storage;
// Every storage call has its own time limit, so a stalled call cannot carry an invocation past its deadline.
const timed = <T>(p: PromiseLike<T>): Promise<T> => Promise.race([Promise.resolve(p), new Promise<never>((_, no) => setTimeout(() => no(new Error('storage_timeout')), STORE_TIMEOUT_MS))]);
export const store: FileStore & { signDownload(bucket: string, path: string, seconds: number): Promise<string> } = {
  async signUpload(bucket, path) { const { data, error } = await timed(storage.from(bucket).createSignedUploadUrl(path)); if (error || !data) throw new Error('sign'); return { url: data.signedUrl, token: data.token }; },
  async signDownload(bucket, path, seconds) { const { data, error } = await timed(storage.from(bucket).createSignedUrl(path, seconds)); if (error || !data?.signedUrl) throw new Error('sign'); return data.signedUrl; },
  async download(bucket, path, maxBytes) { const { data } = await timed(storage.from(bucket).download(path)); if (!data || data.size > maxBytes) return null; return new Uint8Array(await timed(data.arrayBuffer())); },
  async put(bucket, path, bytes) { const { error } = await timed(storage.from(bucket).upload(path, bytes, { contentType: 'application/pdf', upsert: false })); if (error) throw new Error('put'); },
  async remove(bucket, paths) { const { error } = await timed(storage.from(bucket).remove(paths)); if (error) throw new Error('remove'); },
  async list(bucket, prefix) {
    const names: string[] = [];
    for (let offset = 0; offset < 20_000; offset += 1000) {
      const { data, error } = await timed(storage.from(bucket).list(prefix, { limit: 1000, offset, sortBy: { column: 'name', order: 'asc' } }));
      if (error || !data) throw new Error('list');
      names.push(...data.map((o) => o.name)); if (data.length < 1000) break;
    }
    return names;
  },
  async exists(bucket, path) {
    const cut = path.lastIndexOf('/'), folder = cut < 0 ? '' : path.slice(0, cut), name = path.slice(cut + 1);
    const { data, error } = await timed(storage.from(bucket).list(folder, { limit: 100, search: name }));
    if (error || !data) throw new Error('list');
    return data.some((o) => o.name === name);
  },
};
export const db = restDb(`${url}/rest/v1`, serviceKey);

// Backup: five values, normalized and checked strictly (backup.ts: backupSetup). Anything missing or malformed: no backup
// store, every backup process records a FAILED run with the reason, and an erasure is refused until the store answers.
const setup = backupSetup({ endpoint: env('CAREERS_R2_ENDPOINT'), bucket: env('CAREERS_R2_BUCKET'), accessKeyId: env('CAREERS_R2_ACCESS_KEY_ID'), secretAccessKey: env('CAREERS_R2_SECRET_ACCESS_KEY'), key: env('CAREERS_BACKUP_KEY') });
export const backupKey = setup.key, backupProblem = setup.problem;
export const backup: BackupStore | null = setup.r2 ? r2Store(setup.r2) : null;

// Email: five values, normalized and checked strictly (email.ts: emailSetup). Anything missing or malformed: nothing is
// sent, the queue is kept, and the email process records a FAILED run with the reason. The addresses are settings, not code.
const mail = emailSetup({ apiKey: env('CAREERS_RESEND_API_KEY'), from: env('CAREERS_EMAIL_FROM'), replyTo: env('CAREERS_EMAIL_REPLY_TO'), teamTo: env('CAREERS_TEAM_EMAIL'), siteUrl: env('CAREERS_SITE_URL') });
export const email: EmailConfig | null = mail.config, emailProblem = mail.problem;
export const mailer: Mailer | null = mail.config ? resendMailer(mail.apiKey) : null;
export const notice = erasureNotice(mailer, email);   // erasures during a backup outage: the record outside database and store

export const maintenanceDeps = (startedMs: number): MaintenanceDeps => ({ db, store, quarantineBucket: defaults.quarantineBucket, releasedBucket: defaults.releasedBucket, maxBytes: defaults.maxBytes,
  backup, backupKey, backupProblem, copies: backupCopies(backup), records: erasureRecords(backup, backupKey), notice: null, mailer, email, emailProblem, emailEvents: mail.config ? resendEvents(mail.apiKey) : null, log, nowMs: () => Date.now(), startedMs });
export { backupCopies, defaults, erasureRecords };
