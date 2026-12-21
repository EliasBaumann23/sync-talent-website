// STAGED (Package 5, NOT the deployed version). Internal endpoint for the private inspection worker (keyless pull).
// Callers are verified by their Google-signed identity token; everything else gets the answer of a missing function.
import { defaults } from '../_shared/careers/config.ts';
import { googleVerifier } from '../_shared/careers/google-identity.ts';
import { runDue } from '../_shared/careers/maintenance.ts';
import { db, env, log, maintenanceDeps, serviceKey as key, store as runtimeStore, url } from '../_shared/careers/runtime.ts';
import { IDENTITY_HEADER, handleScanner, type LeaseStore } from '../_shared/careers/pull.ts';
import { MAX_RESPONSE_BYTES, readBoundedJson } from '../_shared/careers/scanner.ts';

const store: LeaseStore = runtimeStore;
// The one identity accepted: the worker's dedicated service account, by immutable numeric ID AND e-mail. Neither value is
// a secret. The audience is this endpoint's own address and cannot be configured. Anything unset or malformed: every
// request is answered like a missing function, no document is leased and none can be released (fail closed).
const subject = env('CAREERS_SCANNER_SUBJECT'), email = env('CAREERS_SCANNER_EMAIL');
const configured = /^https:\/\/[a-z0-9]{20}\.supabase\.co$/.test(url) && key.length >= 32 && /^\d{6,30}$/.test(subject) && /^[a-z][a-z0-9-]{4,28}[a-z0-9]@[a-z][a-z0-9-]{4,28}[a-z0-9]\.iam\.gserviceaccount\.com$/.test(email);
const verify = configured ? googleVerifier({ audience: `${url}/functions/v1/careers-scanner`, subject, email }) : null;
const base = { db, store, ticketSecret: key, quarantineBucket: defaults.quarantineBucket, releasedBucket: defaults.releasedBucket, maxBytes: defaults.maxBytes,
  log,   // identifiers and codes only: never a token, ticket or link
  uuid: () => crypto.randomUUID(), nowMs: () => Date.now() };

Deno.serve(async (req) => {
  const startedMs = Date.now();
  const json = (status: number, body: unknown) => new Response(JSON.stringify(body), { status, headers: { 'Content-Type': 'application/json', 'Cache-Control': 'no-store', 'X-Content-Type-Options': 'nosniff' } });
  if (!verify) { await req.body?.cancel(); return json(404, { ok: false }); }
  const r = await handleScanner({ method: req.method, identity: req.headers.get(IDENTITY_HEADER), body: () => readBoundedJson(req, MAX_RESPONSE_BYTES) }, { ...base, verify, startedMs, maintain: () => runDue(maintenanceDeps(startedMs)) });
  if (!req.bodyUsed) await req.body?.cancel();
  return json(r.status, r.body);
});
