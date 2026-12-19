// STAGED (Stage 4.2B revision, NOT the deployed version 1). Internal endpoint: abandoned-upload cleanup and the document inspection queue.
import { createClient } from 'npm:@supabase/supabase-js@2.119.0';
import { defaults } from '../_shared/careers/config.ts';
import { cleanupAbandonedUploads, inspectPendingDocuments } from '../_shared/careers/housekeeping.ts';
import { restDb, safeEqual, type Store } from '../_shared/careers/ports.ts';
import { googleIdToken } from '../_shared/careers/google.ts';
import { httpScanner } from '../_shared/careers/scanner.ts';

const env = (k: string) => Deno.env.get(k) ?? '';
const url = env('SUPABASE_URL'), key = env('SUPABASE_SERVICE_ROLE_KEY');
const storage = createClient(url, key, { auth: { persistSession: false, autoRefreshToken: false } }).storage;
const store: Store = {
  async signUpload() { throw new Error('not available here'); },
  async download(bucket, path, maxBytes) { const { data } = await storage.from(bucket).download(path); if (!data || data.size > maxBytes) return null; return new Uint8Array(await data.arrayBuffer()); },
  async put(bucket, path, bytes) { const { error } = await storage.from(bucket).upload(path, bytes, { contentType: 'application/pdf', upsert: false }); if (error) throw new Error('put'); },
  async remove(bucket, paths) { const { error } = await storage.from(bucket).remove(paths); if (error) throw new Error('remove'); },
};
const base = { db: restDb(`${url}/rest/v1`, key), store, quarantineBucket: defaults.quarantineBucket, log: (event: string, fields?: Record<string, unknown>) => console.log(JSON.stringify({ event, ...fields })), nowMs: () => Date.now() };

// Private inspection service (Stage 4.2B). All three settings present and well-formed, or no scanner at all: without
// one, no document is inspected and none can be released (every CV stays in quarantine).
const scannerUrl = env('CAREERS_SCANNER_URL').replace(/\/+$/, ''), scannerKey = env('CAREERS_SCANNER_SA_KEY'), scannerAudience = env('CAREERS_SCANNER_AUDIENCE') || scannerUrl;
const scanner = /^https:\/\/[a-z0-9-]+(\.[a-z0-9-]+)*\.run\.app$/.test(scannerUrl) && scannerKey ? httpScanner(scannerUrl, googleIdToken(scannerKey, scannerAudience)) : null;

Deno.serve(async (req) => {
  const json = (status: number, body: unknown) => new Response(JSON.stringify(body), { status, headers: { 'Content-Type': 'application/json', 'Cache-Control': 'no-store' } });
  const secret = env('CAREERS_CRON_SECRET'), given = req.headers.get('x-careers-cron') ?? '';
  if (req.method !== 'POST' || secret.length < 32 || !safeEqual(given, secret)) return json(404, { ok: false });   // indistinguishable from a missing function
  let task = ''; try { task = String((await req.json())?.task ?? ''); } catch { /* refused below */ }
  if (task === 'upload_cleanup') return json(200, { ok: true, ...(await cleanupAbandonedUploads(base)) });
  if (task === 'scan_retry') {
    return json(200, { ok: true, ...(await inspectPendingDocuments({ ...base, scanner, releasedBucket: defaults.releasedBucket, maxBytes: defaults.maxBytes, uuid: () => crypto.randomUUID() })) });
  }
  return json(400, { ok: false });
});
