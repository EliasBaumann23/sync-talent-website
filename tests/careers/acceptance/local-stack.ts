// LOCAL SIMULATION of the hosted project for the Package 6 acceptance run. Never contacts the hosted project.
// REAL: the local database with every installed migration plus Migrations D and E (roles, row security, triggers),
//       PostgREST, the staged function logic (careers-apply, careers-staff, careers-scanner incl. maintenance), and,
//       when started with SCANNER_* set, the real scanner worker (qpdf policy + ClamAV).
// STAND-INS: sign-in service (accounts kept in memory, sessions signed with the local key), file storage (memory),
//       Google identity (a key made for this run), bot check (any non-empty token passes; an empty one is refused),
//       email provider and backup store (memory). Hosted-only behaviour is therefore NOT verified here.
import { createHmac, createSign, generateKeyPairSync, randomBytes, randomUUID } from 'node:crypto';
import { handleApply, type Deps } from '../../../supabase/staged-functions/_shared/careers/apply.ts';
import { backupCopies, erasureRecords, type BackupStore } from '../../../supabase/staged-functions/_shared/careers/backup.ts';
import { defaultLimits, defaults, type Config } from '../../../supabase/staged-functions/_shared/careers/config.ts';
import type { Message } from '../../../supabase/staged-functions/_shared/careers/email.ts';
import { googleVerifier } from '../../../supabase/staged-functions/_shared/careers/google-identity.ts';
import { operatorTask, restoreDocument, runDue, runTask, type MaintenanceDeps } from '../../../supabase/staged-functions/_shared/careers/maintenance.ts';
import { restDb, type FileStore } from '../../../supabase/staged-functions/_shared/careers/ports.ts';
import { handleScanner, IDENTITY_HEADER } from '../../../supabase/staged-functions/_shared/careers/pull.ts';
import { readBoundedJson } from '../../../supabase/staged-functions/_shared/careers/scanner.ts';
import { staffOfSession } from '../../../supabase/staged-functions/_shared/careers/session.ts';
import { handleStaff, type StaffDeps } from '../../../supabase/staged-functions/_shared/careers/staff.ts';

const env = process.env, PORT = Number(env['STACK_PORT'] ?? 3998), REST = 'http://127.0.0.1:3999', SECRET = env['JWT_SECRET'] ?? '';
const SELF = `http://127.0.0.1:${PORT}`, PUBLIC_BASE = env['STACK_PUBLIC_BASE'] ?? SELF;   // the address browsers believe they talk to
const b64 = (v: string | Buffer) => Buffer.from(v).toString('base64url');
function jwt(claims: Record<string, unknown>): string {
  const body = `${b64(JSON.stringify({ alg: 'HS256', typ: 'JWT' }))}.${b64(JSON.stringify({ exp: Math.floor(Date.now() / 1000) + 3600, ...claims }))}`;
  return `${body}.${b64(createHmac('sha256', SECRET).update(body).digest())}`;
}
function claimsOf(token: string): Record<string, unknown> | null {
  const [h, p, s] = token.split('.'); if (!h || !p || !s || b64(createHmac('sha256', SECRET).update(`${h}.${p}`).digest()) !== s) return null;
  try { const c = JSON.parse(Buffer.from(p, 'base64url').toString()); return c.exp > Date.now() / 1000 ? c : null; } catch { return null; }
}
const SERVICE = jwt({ role: 'service_role', exp: Math.floor(Date.now() / 1000) + 86400 }), ANON = jwt({ role: 'anon', exp: Math.floor(Date.now() / 1000) + 86400 });
const db = restDb(REST, SERVICE);
const psql = (q: string) => { const r = Bun.spawnSync(['psql', '-h', '/tmp/careers-sql', '-p', '5499', '-U', 'postgres', '-Atq', '-v', 'ON_ERROR_STOP=1', '-c', q]); if (r.exitCode !== 0) throw new Error(r.stderr.toString().slice(0, 300)); return r.stdout.toString().trim(); };
const Q = defaults.quarantineBucket, R = defaults.releasedBucket;

class Files implements FileStore {
  objects = new Map<string, Uint8Array>(); signed = new Map<string, string>(); links = new Map<string, string>();
  async signUpload(bucket: string, path: string) { const token = randomBytes(24).toString('hex'); this.signed.set(token, `${bucket}/${path}`); return { url: `${PUBLIC_BASE}/storage/v1/object/upload/sign/${bucket}/${path}?token=${token}`, token }; }
  async signDownload(bucket: string, path: string) { const token = randomBytes(24).toString('hex'); this.links.set(token, `${bucket}/${path}`); return `${SELF}/storage/v1/object/sign/${bucket}/${path}?token=${token}`; }
  async download(bucket: string, path: string, maxBytes: number) { const o = this.objects.get(`${bucket}/${path}`); return !o || o.length > maxBytes ? null : o; }
  async put(bucket: string, path: string, bytes: Uint8Array) { const k = `${bucket}/${path}`; if (this.objects.has(k)) throw new Error('exists'); this.objects.set(k, bytes); }
  async remove(bucket: string, paths: string[]) { for (const p of paths) this.objects.delete(`${bucket}/${p}`); }
  async exists(bucket: string, path: string) { return this.objects.has(`${bucket}/${path}`); }
  async list(bucket: string, prefix: string) {
    const out = new Set<string>();
    for (const k of this.objects.keys()) { if (!k.startsWith(`${bucket}/`)) continue; const rest = k.slice(bucket.length + 1); if (prefix === '') out.add(rest.split('/')[0]!); else if (rest.startsWith(`${prefix}/`)) out.add(rest.slice(prefix.length + 1)); }
    return [...out];
  }
}
class Vault implements BackupStore {
  objects = new Map<string, Uint8Array>();
  async put(key: string, bytes: Uint8Array) { this.objects.set(key, bytes); }
  async get(key: string) { return this.objects.get(key) ?? null; }
  async remove(key: string) { this.objects.delete(key); }
  async list(prefix: string) { return [...this.objects.keys()].filter((k) => k.startsWith(prefix)); }
}
const files = new Files(), vault = new Vault(), sent: Message[] = [], logs: string[] = [];
const log = (event: string, fields?: Record<string, unknown>) => { logs.push(JSON.stringify({ event, ...fields })); if (logs.length > 5000) logs.shift(); };
const users = new Map<string, { id: string; email: string; password: string }>();
const session = (u: { id: string; email: string }) => jwt({ role: 'authenticated', aud: 'authenticated', sub: u.id, email: u.email });
const userJson = (u: { id: string; email: string }) => ({ id: u.id, aud: 'authenticated', role: 'authenticated', email: u.email, email_confirmed_at: new Date().toISOString(), app_metadata: { provider: 'email' }, user_metadata: {}, created_at: new Date().toISOString() });
// The staged session check, pointed at this stand-in's own sign-in service.
const staffOf = (s: string) => staffOfSession(SELF, 'local', db, s);

const cfg: Config = { ...defaults, allowedOrigins: [], limits: { ...defaultLimits }, limitKey: 'local-limit-key-0123456789abcdef0123456789', turnstileSiteKey: '1x00000000000000000000AA' };
for (const k of Object.keys(cfg.limits) as Array<keyof typeof cfg.limits>) cfg.limits[k] = { window: cfg.limits[k].window, max: 100000 };
const applyDeps: Deps = { db, store: files, cfg, log, randomToken: () => randomBytes(32).toString('hex'), today: () => new Date().toISOString().slice(0, 10),
  verifyBot: async (token) => (typeof token === 'string' && token.length >= 4 ? { ok: true } : { ok: false, reason: 'failed' as const }),   // STAND-IN for Turnstile
  verifyAdminSession: async (s) => (await staffOf(s))?.role === 'admin' };
const BACKUP_KEY = randomBytes(32).toString('base64'), LOCAL_CRON_SECRET = 'local-cron-secret-0123456789abcdef0123456789';
const erase = { db, store: files, quarantineBucket: Q, releasedBucket: R, copies: backupCopies(vault), records: erasureRecords(vault, BACKUP_KEY), notice: null, log, nowMs: () => Date.now() };
const staffDeps: StaffDeps = { ...erase, backup: vault, maxBytes: defaults.maxBytes, randomToken: () => randomBytes(32).toString('hex'), verifyStaff: staffOf,
  asStaff: async <T,>(s: string, fn: string, args: Record<string, unknown>) => { const r = await fetch(`${REST}/rpc/${fn}`, { method: 'POST', headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${s}` }, body: JSON.stringify(args) }); if (!r.ok) throw new Error('rpc'); return (await r.json()) as T; } };
const maintenance = (startedMs: number): MaintenanceDeps => ({ db, store: files, quarantineBucket: Q, releasedBucket: R, maxBytes: defaults.maxBytes, backup: vault, backupKey: BACKUP_KEY, copies: backupCopies(vault), records: erasureRecords(vault, BACKUP_KEY), notice: null, emailEvents: async () => 'delivered',   // STAND-IN for the provider's delivery event
  mailer: { send: async (m: Message) => { sent.push(m); return { ok: true, id: `local-${sent.length}` }; } }, email: { from: 'SYNC TALENT Careers <notifications@example.invalid>', replyTo: 'careers@example.invalid', teamTo: 'team@example.invalid', siteUrl: 'https://example.invalid' },
  log, nowMs: () => Date.now(), startedMs });

// Google identity stand-in for the real worker.
const WORKER = { sub: '100000000000000000001', email: 'careers-scanner-runtime@sync-talent-atlas-scanner.iam.gserviceaccount.com' };
const kp = generateKeyPairSync('rsa', { modulusLength: 2048 }), jwk = { ...kp.publicKey.export({ format: 'jwk' }), kid: 'local', alg: 'RS256', use: 'sig' };
const AUD = `${SELF}/functions/v1/careers-scanner`;
const mint = (aud: string) => { const now = Math.floor(Date.now() / 1000), body = `${b64(JSON.stringify({ alg: 'RS256', typ: 'JWT', kid: 'local' }))}.${b64(JSON.stringify({ iss: 'https://accounts.google.com', aud, azp: WORKER.sub, sub: WORKER.sub, email: WORKER.email, email_verified: true, iat: now, exp: now + 3600 }))}`; return `${body}.${createSign('RSA-SHA256').update(body).sign(kp.privateKey).toString('base64url')}`; };
const verify = googleVerifier({ audience: AUD, subject: WORKER.sub, email: WORKER.email }, (async () => new Response(JSON.stringify({ keys: [jwk] }), { headers: { 'cache-control': 'public, max-age=3600' } })) as unknown as typeof fetch);
const scannerDeps = (startedMs: number) => ({ db, store: files, ticketSecret: 'local-ticket-secret-not-used-anywhere-else-0123456789abcdef', quarantineBucket: Q, releasedBucket: R, maxBytes: defaults.maxBytes, log, uuid: () => randomUUID(), nowMs: () => Date.now(), startedMs, verify, maintain: () => runDue(maintenance(startedMs)) });

let worker: ReturnType<typeof Bun.spawn> | null = null; const WPORT = PORT - 2;   // PORT + 1 is PostgREST, PORT - 1 the TLS listener
if (env['SCANNER_DIR'] && env['SCANNER_SIGNATURES'] && env['SCANNER_CLAMD'] && env['SCANNER_FRESHCLAM']) {
  worker = Bun.spawn(['python3', '-m', 'app.server'], { cwd: env['SCANNER_DIR'], stdout: Bun.file(`/tmp/atlas-acceptance-worker-${PORT}.log`), stderr: 'inherit', env: { PATH: env['PATH'] ?? '', LD_LIBRARY_PATH: env['LD_LIBRARY_PATH'] ?? '', PORT: String(WPORT), SCANNER_DB_DIR: env['SCANNER_SIGNATURES'],
    SCANNER_RUN_DIR: `/tmp/atlas-acceptance-worker-${PORT}`, SCANNER_CLAMD_BIN: env['SCANNER_CLAMD'], SCANNER_FRESHCLAM_BIN: env['SCANNER_FRESHCLAM'], SCANNER_UPDATE_SIGNATURES: '0', SCANNER_BACKEND_URL: AUD, SCANNER_TEST_LOCAL_BACKEND: '1', GCE_METADATA_HOST: `127.0.0.1:${PORT}` } });
}
const CORS = { 'Access-Control-Allow-Origin': '*', 'Access-Control-Allow-Headers': '*', 'Access-Control-Allow-Methods': 'GET, POST, PUT, PATCH, DELETE, OPTIONS, HEAD', 'Access-Control-Expose-Headers': 'content-disposition, content-range' };
const json = (status: number, body: unknown, extra: Record<string, string> = {}) => new Response(JSON.stringify(body), { status, headers: { 'Content-Type': 'application/json', ...CORS, ...extra } });
const bearer = (req: Request) => (req.headers.get('authorization') ?? '').replace(/^Bearer /, '');
const isService = (req: Request) => claimsOf(bearer(req))?.['role'] === 'service_role';

const handler = async (req: Request): Promise<Response> => {
  const u = new URL(req.url), p = u.pathname, started = Date.now();
  if (req.method === 'OPTIONS') return new Response(null, { status: 204, headers: CORS });
  try {
    if (p === '/__local/keys') return json(200, { service: SERVICE, anon: ANON });                       // for the local driver only
    if (p === '/__local/state') return json(200, { objects: [...files.objects.keys()], sent: sent.map((m) => ({ to: m.to, subject: m.subject })), backup: [...vault.objects.keys()], worker: !!worker });
    if (p === '/__local/pump') {                                                                         // local stand-in for the Cloud Scheduler trigger
      if (!worker) return json(503, { ok: false, error: 'no worker' });
      const r = await fetch(`http://127.0.0.1:${WPORT}/v1/run`, { method: 'POST', signal: AbortSignal.timeout(230_000) }); return json(r.status, await r.json());
    }
    if (p.startsWith('/computeMetadata/')) return req.headers.get('metadata-flavor') === 'Google' ? new Response(mint(u.searchParams.get('audience') ?? ''), { headers: { 'Metadata-Flavor': 'Google' } }) : new Response('', { status: 403 });
    // ---- sign-in service (stand-in)
    if (p === '/auth/v1/admin/users' && req.method === 'POST') {
      if (!isService(req)) return json(401, { msg: 'unauthorized' });
      const b = (await req.json()) as { email: string; password: string };
      if ([...users.values()].some((x) => x.email === b.email)) return json(422, { msg: 'exists' });
      const id = randomUUID(); psql(`insert into auth.users(id) values ('${id}')`); users.set(id, { id, email: b.email, password: b.password });
      return json(200, userJson({ id, email: b.email }));
    }
    if (p === '/auth/v1/admin/users' && req.method === 'GET') return isService(req) ? json(200, { users: [...users.values()].map(userJson) }) : json(401, {});
    const del = /^\/auth\/v1\/admin\/users\/([0-9a-f-]{36})$/.exec(p);
    if (del && req.method === 'PUT') { if (!isService(req)) return json(401, {}); const u0 = users.get(del[1]!); if (!u0) return json(404, {}); const b0 = (await req.json()) as { password?: string }; if (typeof b0.password === 'string') u0.password = b0.password; return json(200, userJson(u0)); }
    if (del && req.method === 'DELETE') {
      if (!isService(req)) return json(401, {});
      try { psql(`delete from auth.users where id='${del[1]}'`); } catch { return json(409, { msg: 'still referenced' }); }
      users.delete(del[1]!); return json(200, {});
    }
    if (p === '/auth/v1/token') {
      const b = (await req.json()) as { email?: string; password?: string; refresh_token?: string };
      const found = u.searchParams.get('grant_type') === 'refresh_token' ? users.get(String(b.refresh_token).replace('refresh-', '')) : [...users.values()].find((x) => x.email === b.email && x.password === b.password);
      if (!found) return json(400, { error: 'invalid_grant', error_description: 'Invalid login credentials', msg: 'Invalid login credentials' });
      return json(200, { access_token: session(found), token_type: 'bearer', expires_in: 3600, expires_at: Math.floor(Date.now() / 1000) + 3600, refresh_token: `refresh-${found.id}`, user: userJson(found) });
    }
    if (p === '/auth/v1/user') { const c = claimsOf(bearer(req)); const found = c && typeof c['sub'] === 'string' ? users.get(c['sub']) : undefined; return found ? json(200, userJson(found)) : json(401, { msg: 'invalid session' }); }
    if (p === '/auth/v1/logout') return new Response(null, { status: 204, headers: CORS });
    // ---- database API: the real PostgREST
    if (p.startsWith('/rest/v1/')) {
      const headers = new Headers(req.headers); headers.delete('apikey'); headers.delete('host');
      if (!headers.get('authorization') || bearer(req) === 'local') headers.delete('authorization');
      const r = await fetch(`${REST}/${p.slice('/rest/v1/'.length)}${u.search}`, { method: req.method, headers, body: ['GET', 'HEAD'].includes(req.method) ? undefined : await req.arrayBuffer() });
      const out = new Headers(r.headers); for (const [k, v] of Object.entries(CORS)) out.set(k, v); out.delete('content-encoding'); out.delete('content-length');
      return new Response(r.body, { status: r.status, headers: out });
    }
    // ---- storage (stand-in)
    const up = /^\/storage\/v1\/object\/upload\/sign\/(.+)$/.exec(p);
    if (up && req.method === 'PUT') {
      const key = files.signed.get(u.searchParams.get('token') ?? '');
      if (key !== decodeURIComponent(up[1]!)) return json(403, { error: 'invalid signature' });
      if (files.objects.has(key)) return json(409, { error: 'exists' });
      const bytes = new Uint8Array(await req.arrayBuffer()); if (bytes.length > defaults.maxBytes) return json(413, {});
      files.objects.set(key, bytes); return json(200, { Key: key });
    }
    const signedGet = /^\/storage\/v1\/object\/sign\/(.+)$/.exec(p);
    if (signedGet && req.method === 'GET') { const key = files.links.get(u.searchParams.get('token') ?? ''), bytes = key === decodeURIComponent(signedGet[1]!) ? files.objects.get(key) : undefined; return bytes ? new Response(bytes as BodyInit, { headers: { 'Content-Type': 'application/pdf' } }) : json(key ? 404 : 403, {}); }
    if (p === '/storage/v1/bucket' && req.method === 'GET') return isService(req) ? json(200, [Q, R].map((id) => ({ id, name: id, public: false, file_size_limit: defaults.maxBytes, allowed_mime_types: ['application/pdf'] }))) : json(400, {});
    const listing = /^\/storage\/v1\/object\/list\/([a-z-]+)$/.exec(p);
    if (listing && req.method === 'POST') { if (!isService(req)) return json(400, { error: 'unauthorized' }); const b = (await req.json()) as { prefix?: string }; return json(200, (await files.list(listing[1]!, b.prefix ?? '')).map((name) => ({ name }))); }
    // Direct object access with the backend key (upload, read, delete), as the hosted storage API offers it.
    const direct = /^\/storage\/v1\/object\/(careers-cv-quarantine|careers-cv)\/(.+)$/.exec(p);
    if (direct && isService(req)) {
      const key = `${direct[1]}/${decodeURIComponent(direct[2]!)}`;
      if (req.method === 'POST') { if (files.objects.has(key)) return json(409, { error: 'exists' }); files.objects.set(key, new Uint8Array(await req.arrayBuffer())); return json(200, { Key: key }); }
      if (req.method === 'GET') { const b = files.objects.get(key); return b ? new Response(b as BodyInit, { headers: { 'Content-Type': 'application/pdf' } }) : json(404, { error: 'not found' }); }
      if (req.method === 'DELETE') { files.objects.delete(key); return json(200, {}); }
    }
    if (p.startsWith('/storage/v1/')) return json(400, { error: 'unauthorized' });
    // ---- functions: the staged logic itself
    if (p === '/functions/v1/careers-apply') {
      const r = await handleApply({ method: req.method, contentType: req.headers.get('content-type'), body: await req.text(), ip: '203.0.113.10', origin: `203.0.113.${1 + Math.floor(Math.random() * 250)}` }, applyDeps);
      return json(r.status, r.body);
    }
    if (p === '/functions/v1/careers-staff') {
      let body: unknown = null; try { body = JSON.parse(await req.text()); } catch { /* refused by the handler */ }
      const r = await handleStaff({ method: req.method, authorization: req.headers.get('authorization'), body }, staffDeps);
      if ('file' in r) return new Response(r.file as BodyInit, { status: 200, headers: { ...CORS, 'Content-Type': 'application/pdf', 'Content-Disposition': `attachment; filename="${r.filename}"` } });
      return json(r.status, r.body);
    }
    if (p === '/functions/v1/careers-scanner') { const r = await handleScanner({ method: req.method, identity: req.headers.get(IDENTITY_HEADER), body: () => readBoundedJson(req) }, scannerDeps(started)); return json(r.status, r.body); }
    if (p === '/functions/v1/careers-housekeeping') {   // the operator endpoint, same rules as careers-housekeeping/index.ts; the secret is a local constant
      if (req.method !== 'POST' || req.headers.get('x-careers-cron') !== LOCAL_CRON_SECRET) return json(404, { ok: false });
      const body = (await req.json().catch(() => ({}))) as Record<string, unknown>, task = String(body['task'] ?? ''), d = maintenance(started);
      if (task === 'due') return json(200, { ok: true, tasks: await runDue(d) });
      if (task === 'backup_restore') return json(200, { ok: true, outcome: await restoreDocument(d, String(body['document_id'] ?? '')) });
      const report = await operatorTask(d, task); if (report) return json(200, report);
      const run = runTask(d, task); if (!run) return json(400, { ok: false });
      const r = await run; return json(r.outcome === 'failed' ? 500 : 200, { ...r, ok: r.outcome !== 'failed' });
    }
    return json(404, { error: 'not found' });
  } catch (e) { return json(500, { error: e instanceof Error ? e.message.slice(0, 200) : 'error' }); }
};
Bun.serve({ port: PORT, hostname: '127.0.0.1', idleTimeout: 240, fetch: handler });
// The same service over TLS with a certificate made for this run: the test browser is told to reach the hosted
// address here (host mapping), so the page's own requests, uploads and CORS checks run unmodified.
if (env['STACK_TLS_CERT'] && env['STACK_TLS_KEY']) Bun.serve({ port: PORT - 1, hostname: '127.0.0.1', idleTimeout: 240, fetch: handler, tls: { cert: Bun.file(env['STACK_TLS_CERT']), key: Bun.file(env['STACK_TLS_KEY']) } });
console.log(`local stack ready on ${SELF} (worker: ${worker ? 'real' : 'none'})`);
process.on('SIGTERM', () => { worker?.kill(); process.exit(0); });
