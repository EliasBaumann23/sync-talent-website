// STAGED (Package 5, NOT the deployed version). Public endpoint for candidate applications (no candidate accounts).
import { limitIdentity, trustedCallerAddress } from '../_shared/careers/address.ts';
import { createClient } from 'npm:@supabase/supabase-js@2.119.0';
import { handleApply, MAX_BODY, type Deps } from '../_shared/careers/apply.ts';
import { defaultLimits, defaults, type Config } from '../_shared/careers/config.ts';
import { restDb, type Store } from '../_shared/careers/ports.ts';
import { staffOfSession } from '../_shared/careers/session.ts';
import { verifyTurnstile } from '../_shared/careers/turnstile.ts';

const env = (k: string) => Deno.env.get(k) ?? '';
const list = (k: string) => env(k).split(',').map((s) => s.trim().toLowerCase()).filter(Boolean);
const url = env('SUPABASE_URL'), key = env('SUPABASE_SERVICE_ROLE_KEY');
let limits = defaultLimits;
try { if (env('CAREERS_LIMITS')) limits = { ...defaultLimits, ...JSON.parse(env('CAREERS_LIMITS')) }; } catch { /* keep the defaults */ }
const cfg: Config = { ...defaults, allowedOrigins: list('CAREERS_ALLOWED_ORIGINS'), limits, limitKey: env('CAREERS_LIMIT_KEY'),
  turnstileSiteKey: /^[0-9A-Za-z_-]{10,100}$/.test(env('CAREERS_TURNSTILE_SITE_KEY')) ? env('CAREERS_TURNSTILE_SITE_KEY') : '' };
const storage = createClient(url, key, { auth: { persistSession: false, autoRefreshToken: false } }).storage;
const store: Store = {
  async signUpload(bucket, path) { const { data, error } = await storage.from(bucket).createSignedUploadUrl(path); if (error || !data) throw new Error('sign'); return { url: data.signedUrl, token: data.token }; },
  async download(bucket, path, maxBytes) { const { data } = await storage.from(bucket).download(path); if (!data || data.size > maxBytes) return null; return new Uint8Array(await data.arrayBuffer()); },
  async put(bucket, path, bytes) { const { error } = await storage.from(bucket).upload(path, bytes, { contentType: 'application/pdf', upsert: false }); if (error) throw new Error('put'); },
  async remove(bucket, paths) { const { error } = await storage.from(bucket).remove(paths); if (error) throw new Error('remove'); },
};
const db = restDb(`${url}/rest/v1`, key);
const deps: Deps = {
  db, store, cfg,
  // Acceptance-test vacancies only: the sign-in service and the staff register decide, on every request.
  verifyAdminSession: async (session) => (await staffOfSession(url.replace(/\/+$/, ''), env('SUPABASE_ANON_KEY'), db, session))?.role === 'admin',
  verifyBot: (token, ip) => verifyTurnstile(token, ip, { secret: env('CAREERS_TURNSTILE_SECRET') || undefined, hostnames: list('CAREERS_ALLOWED_HOSTNAMES'), action: 'careers_apply' }),
  log: (event, fields) => console.log(JSON.stringify({ event, ...fields })),   // identifiers and codes only
  randomToken: () => Array.from(crypto.getRandomValues(new Uint8Array(32)), (b) => b.toString(16).padStart(2, '0')).join(''),
  today: () => new Date().toISOString().slice(0, 10),
};

Deno.serve(async (req) => {
  const origin = (req.headers.get('origin') ?? '').toLowerCase();
  const allowed = cfg.allowedOrigins.includes(origin);
  const headers: Record<string, string> = { 'Content-Type': 'application/json', 'Cache-Control': 'no-store', 'X-Content-Type-Options': 'nosniff', Vary: 'Origin',
    ...(allowed ? { 'Access-Control-Allow-Origin': origin, 'Access-Control-Allow-Headers': 'content-type, apikey, authorization', 'Access-Control-Allow-Methods': 'POST, OPTIONS', 'Access-Control-Max-Age': '600' } : {}) };
  if (req.method === 'OPTIONS') return new Response(null, { status: allowed ? 204 : 403, headers });
  if (!allowed || !cfg.limitKey) return new Response(JSON.stringify({ ok: false, code: 'temporary' }), { status: allowed ? 503 : 403, headers });
  // Stage 4.2B: only the platform's own statement of the caller's address is used. Without a valid one the request is
  // refused before anything is read or counted; `x-forwarded-for` is never consulted.
  const ip = trustedCallerAddress((name) => req.headers.get(name));
  if (!ip) { deps.log('address_unavailable'); return new Response(JSON.stringify({ ok: false, code: 'temporary' }), { status: 503, headers }); }
  // Size is enforced while reading, not from the declared length.
  let body = ''; const reader = req.body?.getReader(); const decoder = new TextDecoder();
  if (reader) for (;;) { const { done, value } = await reader.read(); if (done) break; body += decoder.decode(value, { stream: true }); if (body.length > MAX_BODY) { await reader.cancel(); break; } }
  const r = await handleApply({ method: req.method, contentType: req.headers.get('content-type'), body, ip, origin: limitIdentity(ip) }, deps);   // limits: per IPv4 address, per IPv6 /64 network
  return new Response(JSON.stringify(r.body), { status: r.status, headers });
});
