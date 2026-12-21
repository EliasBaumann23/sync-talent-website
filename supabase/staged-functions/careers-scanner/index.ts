// STAGED (Stage 4.2B revision 3, NOT deployed). Internal endpoint for the private inspection worker (keyless pull).
// Callers are verified by their Google-signed identity token; everything else gets the answer of a missing function.
import { createClient } from 'npm:@supabase/supabase-js@2.119.0';
import { defaults } from '../_shared/careers/config.ts';
import { googleVerifier } from '../_shared/careers/google-identity.ts';
import { restDb } from '../_shared/careers/ports.ts';
import { IDENTITY_HEADER, handleScanner, type LeaseStore } from '../_shared/careers/pull.ts';
import { MAX_RESPONSE_BYTES, STORE_TIMEOUT_MS, readBoundedJson } from '../_shared/careers/scanner.ts';

const env = (k: string) => Deno.env.get(k) ?? '';
const url = env('SUPABASE_URL').replace(/\/+$/, ''), key = env('SUPABASE_SERVICE_ROLE_KEY');
const storage = createClient(url, key, { auth: { persistSession: false, autoRefreshToken: false } }).storage;
// Every storage call has its own time limit, so a stalled call cannot carry an invocation past its deadline.
const timed = <T>(p: Promise<T>): Promise<T> => Promise.race([p, new Promise<never>((_, no) => setTimeout(() => no(new Error('storage_timeout')), STORE_TIMEOUT_MS))]);
const store: LeaseStore = {
  async signUpload() { throw new Error('not available here'); },
  async signDownload(bucket, path, seconds) { const { data, error } = await timed(storage.from(bucket).createSignedUrl(path, seconds)); if (error || !data?.signedUrl) throw new Error('sign'); return data.signedUrl; },
  async download(bucket, path, maxBytes) { const { data } = await timed(storage.from(bucket).download(path)); if (!data || data.size > maxBytes) return null; return new Uint8Array(await timed(data.arrayBuffer())); },
  async put(bucket, path, bytes) { const { error } = await timed(storage.from(bucket).upload(path, bytes, { contentType: 'application/pdf', upsert: false })); if (error) throw new Error('put'); },
  async remove(bucket, paths) { const { error } = await timed(storage.from(bucket).remove(paths)); if (error) throw new Error('remove'); },
};
// The one identity accepted: the worker's dedicated service account, by immutable numeric ID AND e-mail. Neither value is
// a secret. The audience is this endpoint's own address and cannot be configured. Anything unset or malformed: every
// request is answered like a missing function, no document is leased and none can be released (fail closed).
const subject = env('CAREERS_SCANNER_SUBJECT'), email = env('CAREERS_SCANNER_EMAIL');
const configured = /^https:\/\/[a-z0-9]{20}\.supabase\.co$/.test(url) && key.length >= 32 && /^\d{6,30}$/.test(subject) && /^[a-z][a-z0-9-]{4,28}[a-z0-9]@[a-z][a-z0-9-]{4,28}[a-z0-9]\.iam\.gserviceaccount\.com$/.test(email);
const verify = configured ? googleVerifier({ audience: `${url}/functions/v1/careers-scanner`, subject, email }) : null;
const base = { db: restDb(`${url}/rest/v1`, key), store, ticketSecret: key, quarantineBucket: defaults.quarantineBucket, releasedBucket: defaults.releasedBucket, maxBytes: defaults.maxBytes,
  log: (event: string, fields?: Record<string, unknown>) => console.log(JSON.stringify({ event, ...fields })),   // identifiers and codes only: never a token, ticket or link
  uuid: () => crypto.randomUUID(), nowMs: () => Date.now() };

Deno.serve(async (req) => {
  const startedMs = Date.now();
  const json = (status: number, body: unknown) => new Response(JSON.stringify(body), { status, headers: { 'Content-Type': 'application/json', 'Cache-Control': 'no-store', 'X-Content-Type-Options': 'nosniff' } });
  if (!verify) { await req.body?.cancel(); return json(404, { ok: false }); }
  const r = await handleScanner({ method: req.method, identity: req.headers.get(IDENTITY_HEADER), body: () => readBoundedJson(req, MAX_RESPONSE_BYTES) }, { ...base, verify, startedMs });
  if (!req.bodyUsed) await req.body?.cancel();
  return json(r.status, r.body);
});
