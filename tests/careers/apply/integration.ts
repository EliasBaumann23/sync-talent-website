// Isolated test of the staged application backend. REAL: the database (Migration C applied, real roles, row security,
// triggers) and the backend logic. MOCK: the file store, the bot check and the inspection service. FICTIONAL data only.
import { createHmac, randomBytes, randomUUID } from 'node:crypto';
import { handleApply, type Deps } from '../../../supabase/staged-functions/_shared/careers/apply.ts';
import { defaultLimits, defaults, type Config } from '../../../supabase/staged-functions/_shared/careers/config.ts';
import { cleanupAbandonedUploads, inspectPendingDocuments } from '../../../supabase/staged-functions/_shared/careers/housekeeping.ts';
import { restDb, sha256Hex, type BotResult, type Db, type Store } from '../../../supabase/staged-functions/_shared/careers/ports.ts';
import { processDocument, type InspectionRequest, type Scanner } from '../../../supabase/staged-functions/_shared/careers/scanner.ts';
import { verifyTurnstile } from '../../../supabase/staged-functions/_shared/careers/turnstile.ts';
import { sanitizeFilename, validateFields } from '../../../supabase/staged-functions/_shared/careers/validation.ts';
import { emptyValues, validateApplication, type ApplicationValues } from '../../../src/lib/careers/application';

const REST = 'http://127.0.0.1:3999', ADMIN = '11111111-1111-4111-8111-111111111111', EDITOR = '22222222-2222-4222-8222-222222222222', OUTSIDER = '33333333-3333-4333-8333-333333333333';
const b64 = (v: string | Buffer) => Buffer.from(v).toString('base64url');
function jwt(role: string, sub?: string): string {
  const body = `${b64(JSON.stringify({ alg: 'HS256', typ: 'JWT' }))}.${b64(JSON.stringify({ role, ...(sub ? { sub } : {}), exp: Math.floor(Date.now() / 1000) + 3600 }))}`;
  return `${body}.${b64(createHmac('sha256', process.env['JWT_SECRET'] ?? '').update(body).digest())}`;
}
const db = restDb(REST, jwt('service_role'));
const as = (sub: string | null) => async (path: string, init: RequestInit = {}) => fetch(`${REST}${path}`, { ...init, headers: { 'Content-Type': 'application/json', Prefer: 'return=representation', ...(sub ? { Authorization: `Bearer ${jwt('authenticated', sub)}` } : {}) } });
function sql(q: string, role = 'postgres'): string {
  const r = Bun.spawnSync(['psql', '-h', '/tmp/careers-sql', '-p', '5499', '-U', 'postgres', '-Atq', '-v', 'ON_ERROR_STOP=1', '-c', role === 'postgres' ? q : `set role ${role}; ${q}`]);
  if (r.exitCode !== 0) throw new Error(`sql failed: ${r.stderr.toString().slice(0, 200)}`);
  return r.stdout.toString().trim();
}
const counts = () => sql(`select concat_ws(',', (select count(*) from public.careers_applications), (select count(*) from public.careers_candidates), (select count(*) from public.careers_application_documents), (select count(*) from public.careers_consents))`);

// MOCK file store with the documented behaviour of a private bucket: only signed locations accept a browser upload, an existing object is never overwritten.
class MemoryStore implements Store {
  objects = new Map<string, Uint8Array>(); signed = new Set<string>();
  async signUpload(bucket: string, path: string) { this.signed.add(`${bucket}/${path}`); return { url: `mem://${bucket}/${path}`, token: 'signed' }; }
  async download(bucket: string, path: string, maxBytes: number) { const o = this.objects.get(`${bucket}/${path}`); return !o || o.length > maxBytes ? null : o; }
  async put(bucket: string, path: string, bytes: Uint8Array) { const k = `${bucket}/${path}`; if (this.objects.has(k)) throw new Error('exists'); this.objects.set(k, bytes); }
  async remove(bucket: string, paths: string[]) { for (const p of paths) this.objects.delete(`${bucket}/${p}`); }
  browserUpload(url: string, bytes: Uint8Array): number { const k = url.replace('mem://', ''); if (!this.signed.has(k)) return 403; if (this.objects.has(k)) return 409; this.objects.set(k, bytes); return 200; }
}
const pdf = (text = 'Fictional CV', pad = 0) => new TextEncoder().encode(`%PDF-1.4\n1 0 obj\n<< /Type /Catalog >>\nendobj\n% ${text} ${'x'.repeat(pad)}\ntrailer\n<< /Root 1 0 R >>\n%%EOF\n`);
const store = new MemoryStore();
let bot: BotResult = { ok: true };
const cfg: Config = { ...defaults, allowedOrigins: [], limits: { ...defaultLimits }, limitKey: 'local-limit-key-0123456789abcdef0123456789', maxOpenPerJob: 500, maxOpenTotal: 5000 };
for (const k of Object.keys(cfg.limits) as Array<keyof typeof cfg.limits>) cfg.limits[k] = { window: cfg.limits[k].window, max: 100000 };   // limits are exercised in their own tests
const base: Deps = { db, store, cfg, verifyBot: async () => bot, log: () => {}, randomToken: () => randomBytes(32).toString('hex'), today: () => '2026-12-17' };
let ipSeq = 0;
const call = async (body: unknown, deps: Deps = base, ip = `198.51.100.${(ipSeq++ % 250) + 1}`) => handleApply({ method: 'POST', contentType: 'application/json', body: typeof body === 'string' ? body : JSON.stringify(body), ip }, deps);
const fields = (over: Record<string, unknown> = {}) => ({ first_name: 'María José', last_name: "O'Brien-Müller", email: `c${randomUUID().slice(0, 8)}@example.invalid`, phone: '+52 55 0000 0000', location: 'Puebla, México', position: 'Plant Director', linkedin_url: null, comments: null, ...over });
const NOTICE = () => sql(`select id from public.careers_privacy_notices where language='en' and effective_from<=now() order by effective_from desc, created_at desc limit 1`);
async function begin(slug = 'fictional-open', deps: Deps = base, bytes: Uint8Array | null = pdf()) {
  const s = await call({ action: 'start', slug, turnstile_token: 'ok' }, deps);
  if (!s.body['ok']) throw new Error(`start refused: ${s.body['code']}`);
  const up = s.body['upload'] as { url: string };
  if (bytes) store.browserUpload(up.url, bytes);
  return { attempt_id: s.body['attempt_id'] as string, attempt_token: s.body['attempt_token'] as string, url: up.url };
}
const fin = (a: { attempt_id: string; attempt_token: string }, over: Record<string, unknown> = {}, deps: Deps = base) =>
  call({ action: 'finalize', attempt_id: a.attempt_id, attempt_token: a.attempt_token, language: 'en', notice_id: NOTICE(), recruitment_consent: true, talent_pool_consent: false, cv_filename: 'María CV.pdf', fields: fields(), ...over }, deps);

const results: Array<[string, boolean, string]> = [];
async function check(name: string, run: () => Promise<unknown>) { try { await run(); results.push([name, true, '']); } catch (e) { results.push([name, false, e instanceof Error ? e.message : String(e)]); } }
function eq(actual: unknown, expected: unknown, what = '') { const a = JSON.stringify(actual), e = JSON.stringify(expected); if (a !== e) throw new Error(`${what}: expected ${e}, got ${a}`); }
const code = (r: { status: number; body: Record<string, unknown> }) => (r.body['ok'] ? 'ok' : `${r.status} ${r.body['code']}`);

// ---------- Application processing ----------
await check('A01 valid fictional application, end to end', async () => {
  const ctx = await call({ action: 'context', slug: 'fictional-open', language: 'en' });
  eq([ctx.body['accepting'], (ctx.body['notice'] as { version: string }).version], [true, 'TEST-1'], 'context');
  const before = counts(); const a = await begin(); const f = fields({ email: 'Valid.One@Example.invalid', comments: '  Available from March.  ' });
  const r = await fin(a, { fields: f, talent_pool_consent: true });
  if (!/^APP-\d{4}-[0-9A-F]{10}$/.test(String(r.body['reference']))) throw new Error(`reference ${JSON.stringify(r.body)}`);
  eq(Object.keys(r.body).sort(), ['ok', 'reference'], 'the confirmation carries nothing but the reference');
  eq(sql(`select concat_ws('|', a.status, a.match_status, a.language, a.submitted_email_normalized, a.comments, d.bucket, d.inspection_status, d.scan_status, d.original_filename, d.size_bytes, c.talent_pool,
    (select string_agg(purpose||':'||action, ',' order by purpose) from public.careers_consents o where o.application_id=a.id))
    from public.careers_applications a join public.careers_application_documents d on d.application_id=a.id join public.careers_candidates c on c.id=a.candidate_id where a.reference='${r.body['reference']}'`),
    `new|new|en|valid.one@example.invalid|Available from March.|careers-cv-quarantine|pending|pending|María CV.pdf|${pdf().length}|t|recruitment:granted,talent_pool:granted`, 'stored records');
  eq(sql(`select (d.sha256='${await sha256Hex(pdf())}') from public.careers_application_documents d join public.careers_applications a on a.id=d.application_id where a.reference='${r.body['reference']}'`), 't', 'checksum of the stored bytes');
  if (counts() === before) throw new Error('nothing written');
});
await check('A02 missing fields, invalid lengths and non-text values are refused and write nothing', async () => {
  const before = counts(); const a = await begin();
  for (const [over, bad] of [[{ first_name: '' }, 'first_name'], [{ last_name: null }, 'last_name'], [{ email: 'nope' }, 'email'], [{ phone: 'abc' }, 'phone'], [{ location: 'x'.repeat(161) }, 'location'],
    [{ position: 'x'.repeat(161) }, 'position'], [{ comments: 'x'.repeat(2001) }, 'comments'], [{ first_name: '<script>' }, 'first_name'], [{ linkedin_url: 'https://evil.example/in/x' }, 'linkedin_url'], [{ first_name: { a: 1 } }, 'first_name']] as const) {
    const r = await fin(a, { fields: fields(over) }); eq([r.status, r.body['code'], r.body['fields']], [422, 'invalid', [bad]], JSON.stringify(over));
  }
  eq(code(await fin(a, { language: 'fr' })), '422 invalid', 'language'); eq(code(await fin(a, { talent_pool_consent: 'no' })), '422 invalid', 'optional consent type');
  eq(code(await call('not json')), '422 invalid', 'body'); eq(code(await call({ action: 'delete-everything' })), '422 invalid', 'action'); eq(code(await call('x'.repeat(40000))), '422 invalid', 'size');
  eq((await handleApply({ method: 'GET', contentType: null, body: '', ip: null }, base)).status, 405, 'method');
  eq((await handleApply({ method: 'POST', contentType: 'text/plain', body: '{}', ip: null }, base)).status, 422, 'content type');
  eq(counts(), before, 'counts');
});
await check('A03 privacy notice: unknown, inactive and superseded versions are refused; the new one must be acknowledged', async () => {
  const before = counts(); const a = await begin(); const old = NOTICE();
  eq(code(await fin(a, { notice_id: randomUUID() })), '409 notice_changed', 'unknown notice');
  const future = sql(`insert into public.careers_privacy_notices(version,language,effective_from,content_sha256,public_url) values('TEST-FUTURE','en',now()+interval '30 days',repeat('b',64),'https://example.invalid/privacy') returning id`);
  eq(code(await fin(a, { notice_id: future })), '409 notice_changed', 'notice not yet in force');
  eq(code(await fin(a, { language: 'es' })), '409 notice_unavailable', 'no Spanish notice in force');
  sql(`insert into public.careers_privacy_notices(version,language,effective_from,content_sha256,public_url) values('TEST-2','en',now(),repeat('c',64),'https://example.invalid/privacy')`);   // the notice changes during the session
  eq(code(await fin(a, { notice_id: old })), '409 notice_changed', 'superseded notice');
  eq(counts(), before, 'counts');
  const r = await fin(a); eq(code(r), 'ok', 'renewed acknowledgment');
  eq(sql(`select n.version from public.careers_consents o join public.careers_privacy_notices n on n.id=o.notice_id join public.careers_applications a on a.id=o.application_id where a.reference='${r.body['reference']}' group by 1`), 'TEST-2', 'consent names the notice in force');
});
await check('A04 required consent missing is refused; optional consent declined is recorded as declined', async () => {
  const before = counts(); const a = await begin();
  for (const v of [false, undefined, 'true', null]) eq(code(await fin(a, { recruitment_consent: v })), '422 consent_required', String(v));
  eq(counts(), before, 'counts');
  const r = await fin(a, { talent_pool_consent: false });
  eq(sql(`select string_agg(purpose||':'||action, ',' order by purpose)||'|'||bool_or(c.talent_pool) from public.careers_consents o join public.careers_applications a on a.id=o.application_id join public.careers_candidates c on c.id=a.candidate_id where a.reference='${r.body['reference']}'`), 'recruitment:granted,talent_pool:declined|false', 'consents');
});
await check('A05 duplicate click, browser retry and lost-response retry return the first result once', async () => {
  const a = await begin(); const f = fields(); const r1 = await fin(a, { fields: f }); const after = counts();
  const r2 = await fin(a, { fields: f }); eq(r2.body, r1.body, 'retry');
  store.objects.delete(a.url.replace('mem://', ''));   // the file has since moved on
  eq((await fin(a, { fields: f })).body, r1.body, 'retry after the file moved');
  eq(code(await fin(a, { fields: { ...f, phone: '+1 000 000 0000' } })), '409 conflict', 'same attempt, other details');
  eq(code(await fin({ attempt_id: a.attempt_id, attempt_token: randomBytes(32).toString('hex') }, { fields: f })), '404 attempt_unknown', 'wrong token learns nothing');
  eq(counts(), after, 'counts');
});
await check('A06 ten simultaneous finalizations of one attempt create one application', async () => {
  const before = counts().split(',').map(Number); const a = await begin(); const f = fields(); const notice = NOTICE();
  const rs = await Promise.all(Array.from({ length: 10 }, () => fin(a, { fields: f, notice_id: notice })));
  eq(new Set(rs.map((r) => String(r.body['reference']))).size, 1, `one reference (${rs.map(code).join(',')})`);
  eq(counts().split(',').map(Number).map((n, i) => n - before[i]!), [1, 1, 1, 2], 'rows added');
});
await check('A07 eight simultaneous separate applications with one email: eight applications, one candidate, no merge', async () => {
  const email = `same${randomUUID().slice(0, 6)}@example.invalid`; const attempts = await Promise.all(Array.from({ length: 8 }, () => begin('fictional-many')));
  const rs = await Promise.all(attempts.map((a, i) => fin(a, { fields: fields({ email: i % 2 ? email.toUpperCase() : email, first_name: `Person${i}` }) })));
  eq(rs.map(code), Array(8).fill('ok'), 'all accepted');
  eq(sql(`select concat_ws('|', count(*), count(distinct reference), count(*) filter (where match_status='new'), count(*) filter (where match_status='suggested' and candidate_id is null), count(*) filter (where repeat_of is not null)) from public.careers_applications where submitted_email_normalized='${email}'`), '8|8|1|7|7', 'applications');
  eq(sql(`select count(*) from public.careers_candidates where email_normalized='${email}'`), '1', 'candidates');
});
await check('A08 closed, external, draft and unknown vacancies; closure and expiry between start and finalization', async () => {
  for (const slug of ['fictional-external', 'fictional-draft', 'no-such-vacancy']) {
    eq([(await call({ action: 'context', slug, language: 'en' })).body['reason'], code(await call({ action: 'start', slug, turnstile_token: 'ok' }))], ['closed', '409 closed'], slug);
  }
  const before = counts(); const a = await begin('fictional-closing'), b = await begin('fictional-expiring');
  sql(`update public.careers_jobs set status='closed' where slug='fictional-closing'`, 'service_role');
  eq(code(await fin(a)), '409 closed', 'closed during the upload');
  sql(`update public.careers_jobs set expires_at=now()+interval '1500 milliseconds' where slug='fictional-expiring'`, 'service_role');
  await new Promise((r) => setTimeout(r, 1800));
  eq(code(await fin(b)), '409 closed', 'expired during the upload (real time)');
  eq(code(await call({ action: 'start', slug: 'fictional-expiring', turnstile_token: 'ok' })), '409 closed', 'expired vacancy start');
  // the database's own rule, without the backend logic: a direct insert for the expired vacancy (closes the local half of tests 06 and B17)
  let refused = ''; try { sql(`insert into public.careers_applications(job_id, submitted_first_name) select id, 'Ana' from public.careers_jobs where slug='fictional-expiring'`, 'service_role'); } catch (e) { refused = String(e); }
  if (!refused.includes('not accepting applications')) throw new Error(`direct insert: ${refused}`);
  eq(counts(), before, 'counts');
});
await check('A09 native applications switched off: nothing opens, nothing finalizes', async () => {
  const before = counts(); const a = await begin();
  sql(`CREATE OR REPLACE FUNCTION public.careers_native_applications_enabled() RETURNS boolean LANGUAGE sql STABLE SET search_path = pg_catalog AS $$ SELECT false $$`);
  try {
    eq((await call({ action: 'context', slug: 'fictional-open', language: 'en' })).body['reason'], 'disabled', 'context');
    eq(code(await call({ action: 'start', slug: 'fictional-open', turnstile_token: 'ok' })), '409 disabled', 'start');
    eq(code(await fin(a)), '409 disabled', 'finalize'); eq(counts(), before, 'counts');
  } finally { sql(`CREATE OR REPLACE FUNCTION public.careers_native_applications_enabled() RETURNS boolean LANGUAGE sql STABLE SET search_path = pg_catalog AS $$ SELECT true $$`); }
});
// ---------- Upload security (file store MOCKED) ----------
await check('U01 [mock store] the location is chosen by the database; other locations and overwrites are useless', async () => {
  const a = await begin('fictional-open', base, null), b = await begin('fictional-open', base, null);
  if (!/^mem:\/\/careers-cv-quarantine\/[0-9a-f-]{36}\/[0-9a-f-]{36}$/.test(a.url) || a.url === b.url) throw new Error(`locations ${a.url} ${b.url}`);
  eq(store.browserUpload(`mem://careers-cv-quarantine/${randomUUID()}/${randomUUID()}`, pdf()), 403, 'a location that was never authorized');
  eq(store.browserUpload('mem://careers-cv/' + a.url.split('/').slice(3).join('/'), pdf()), 403, 'the staff bucket');
  eq(code(await fin(a)), '409 cv_missing', 'missing upload');
  eq(store.browserUpload(b.url, pdf('B')), 200, 'authorized upload'); eq(store.browserUpload(b.url, pdf('overwrite')), 409, 'overwrite');
  eq(code(await fin(a)), '409 cv_missing', "another attempt's file is not used");
  eq(code(await fin({ attempt_id: a.attempt_id, attempt_token: b.attempt_token })), '404 attempt_unknown', "another attempt's token");
  const r = await fin(b);
  eq(sql(`select d.sha256 from public.careers_application_documents d join public.careers_applications a on a.id=d.application_id where a.reference='${r.body['reference']}'`), await sha256Hex(pdf('B')), 'the first upload is the document');
});
await check('U02 [mock store] empty, non-PDF and oversized content is refused, removed and the attempt closed', async () => {
  const before = counts();
  for (const [bytes, expected] of [[new Uint8Array(0), '422 cv_invalid'], [new TextEncoder().encode('MZ\u0090 this is not a PDF'), '422 cv_invalid'], [new TextEncoder().encode('%PDF-1.4 truncated'), '422 cv_invalid'], [pdf('big', 10_485_760), '409 cv_missing']] as const) {
    const a = await begin('fictional-open', base, bytes); eq(code(await fin(a)), expected, `${bytes.length} bytes`);
    if (expected.includes('cv_invalid')) {
      eq(store.objects.has(a.url.replace('mem://', '')), false, 'object removed'); eq(code(await fin(a)), '410 attempt_expired', 'attempt closed');
      // the signed address is still valid: a late second upload lands, is never accepted, and is swept once the address has expired
      store.objects.set(a.url.replace('mem://', ''), pdf('late upload')); eq(code(await fin(a)), '410 attempt_expired', 'late upload not accepted');
      eq(sql(`select (removed_at is null and consumed_at is null)::text from public.careers_upload_intents where id='${a.attempt_id}'`), 'true', 'still counted as unfinished');
      sql(`update public.careers_upload_intents set created_at=now()-interval '3 hours' where id='${a.attempt_id}'`);
      await cleanupAbandonedUploads({ db, store, quarantineBucket: cfg.quarantineBucket, log: () => {}, nowMs: () => Date.now() });
      eq([store.objects.has(a.url.replace('mem://', '')), sql(`select (removed_at is not null)::text from public.careers_upload_intents where id='${a.attempt_id}'`)], [false, 'true'], 'late upload swept');
    }
  }
  eq(counts(), before, 'counts');
});
await check('U03 expired authorization; a repeated start gives a new, separate attempt', async () => {
  const before = counts(); const a = await begin();
  sql(`update public.careers_upload_intents set expires_at=now()-interval '1 second' where id='${a.attempt_id}'`, 'service_role');
  eq(code(await fin(a)), '410 attempt_expired', 'expired'); eq(counts(), before, 'counts');
  const b = await begin(); if (b.attempt_id === a.attempt_id || b.attempt_token === a.attempt_token || b.url === a.url) throw new Error('attempt reused');
  eq(code(await call({ action: 'start', slug: 'fictional-open', turnstile_token: 'ok', attempt_id: a.attempt_id, storage_path: 'x/y' })), 'ok', 'client-supplied attempt or path is ignored');
});
await check('U04 [mock store] database failure after the upload leaves nothing half-written; the retry succeeds', async () => {
  const before = counts(); const a = await begin(); const f = fields();
  const broken: Db = { ...db, rpc: (fn, args) => (fn === 'careers_submit_application' ? Promise.reject(new Error('down')) : db.rpc(fn, args)) };
  eq(code(await fin(a, { fields: f }, { ...base, db: broken })), '503 temporary', 'failure'); eq(counts(), before, 'counts');
  eq(store.objects.has(a.url.replace('mem://', '')), true, 'upload kept for the retry');
  eq(code(await fin(a, { fields: f })), 'ok', 'retry');
});
await check('U05 [mock store] abandoned uploads are found and removed; live and finished attempts are untouched', async () => {
  const old = await begin(), live = await begin(), done = await begin(); await fin(done);
  sql(`update public.careers_upload_intents set created_at=now()-interval '3 hours', expires_at=now()-interval '165 minutes' where id='${old.attempt_id}'`);
  const h = { db, store, quarantineBucket: cfg.quarantineBucket, log: () => {}, nowMs: () => Date.now() };
  const [r1, r2] = await Promise.all([cleanupAbandonedUploads(h), cleanupAbandonedUploads(h)]);
  eq([r1.ran, r2.ran].sort(), [false, true], 'only one of two simultaneous runs works'); eq(r1.processed + r2.processed, 1, 'removed');
  eq([old, live, done].map((x) => store.objects.has(x.url.replace('mem://', ''))), [false, true, true], 'objects');
  eq(sql(`select string_agg((removed_at is not null)::text, ',' order by created_at) from public.careers_upload_intents where id in ('${old.attempt_id}','${live.attempt_id}','${done.attempt_id}')`), 'true,false,false', 'markers');
  eq(code(await fin(old)), '410 attempt_expired', 'a removed attempt cannot be finalized');
  eq(sql(`select status||'|'||processed from public.careers_job_runs where job='upload_cleanup' order by started_at desc limit 1`), 'succeeded|1', 'run register');
});
// ---------- Abuse protection ----------
await check('B01 [mock bot check] invalid, expired or replayed token: refused before any upload authorization', async () => {
  const n = () => sql(`select count(*) from public.careers_upload_intents`); const before = n(); const signed = store.signed.size;
  bot = { ok: false, reason: 'invalid' }; eq(code(await call({ action: 'start', slug: 'fictional-open', turnstile_token: 'bad' })), '403 bot_check_failed', 'invalid');
  bot = { ok: false, reason: 'unavailable' }; eq(code(await call({ action: 'start', slug: 'fictional-open', turnstile_token: 'ok' })), '503 temporary', 'verification unavailable');
  bot = { ok: true }; eq([n(), store.signed.size], [before, signed], 'no attempt, no signed address');
});
await check('B02 Turnstile verifier: fails closed on every unusable answer [mock transport]', async () => {
  const o = { secret: 'real-looking-secret', hostnames: ['sync-talent.io'], action: 'careers_apply' };
  const reply = (body: unknown, status = 200) => (async () => new Response(typeof body === 'string' ? body : JSON.stringify(body), { status })) as unknown as typeof fetch;
  const good = { success: true, hostname: 'sync-talent.io', action: 'careers_apply' };
  const cases: Array<[string, Parameters<typeof verifyTurnstile>[2], unknown, string]> = [
    ['valid', { ...o, fetchFn: reply(good) }, 'tok', 'ok'], ['wrong site', { ...o, fetchFn: reply({ ...good, hostname: 'evil.example' }) }, 'tok', 'invalid'],
    ['wrong action', { ...o, fetchFn: reply({ ...good, action: 'login' }) }, 'tok', 'invalid'], ['expired or replayed', { ...o, fetchFn: reply({ success: false, 'error-codes': ['timeout-or-duplicate'] }) }, 'tok', 'invalid'],
    ['invalid token', { ...o, fetchFn: reply({ success: false, 'error-codes': ['invalid-input-response'] }) }, 'tok', 'invalid'], ['Cloudflare error', { ...o, fetchFn: reply({ success: false, 'error-codes': ['internal-error'] }) }, 'tok', 'unavailable'],
    ['wrong secret', { ...o, fetchFn: reply({ success: false, 'error-codes': ['invalid-input-secret'] }) }, 'tok', 'unavailable'], ['HTTP 500', { ...o, fetchFn: reply('oops', 500) }, 'tok', 'unavailable'],
    ['not JSON', { ...o, fetchFn: reply('<html>') }, 'tok', 'unavailable'], ['no success field', { ...o, fetchFn: reply({ hostname: 'sync-talent.io' }) }, 'tok', 'unavailable'],
    ['network failure', { ...o, fetchFn: (async () => { throw new Error('down'); }) as unknown as typeof fetch }, 'tok', 'unavailable'],
    ['timeout', { ...o, timeoutMs: 50, fetchFn: ((_: unknown, init: RequestInit) => new Promise((_, rej) => init.signal?.addEventListener('abort', () => rej(new Error('aborted'))))) as unknown as typeof fetch }, 'tok', 'unavailable'],
    ['no secret', { ...o, secret: undefined, fetchFn: reply(good) }, 'tok', 'unavailable'], ['empty token', { ...o, fetchFn: reply(good) }, '', 'invalid'], ['token not text', { ...o, fetchFn: reply(good) }, { a: 1 }, 'invalid'],
    ['oversized token', { ...o, fetchFn: reply(good) }, 'x'.repeat(2049), 'invalid'],
    ['always-pass test secret in production mode', { ...o, secret: '1x0000000000000000000000000000000AA', fetchFn: reply(good) }, 'tok', 'unavailable'],
  ];
  for (const [name, opts, token, want] of cases) { const r = await verifyTurnstile(token, null, opts); eq(r.ok ? 'ok' : r.reason, want, name); }
});
if (process.env['TURNSTILE_LIVE'] === '1') await check("B03 Turnstile verifier against Cloudflare's public test keys [live call, dummy keys, no account]", async () => {
  const o = { hostnames: [], action: 'careers_apply', allowTestKeys: true };
  const r = async (secret: string) => { const v = await verifyTurnstile('XXXX.DUMMY.TOKEN.XXXX', null, { ...o, secret }); return v.ok ? 'ok' : v.reason; };
  eq([await r('1x0000000000000000000000000000000AA'), await r('2x0000000000000000000000000000000AA'), await r('3x0000000000000000000000000000000AA')], ['ok', 'invalid', 'invalid'], 'pass / fail / already spent');
});
await check('B04 request limits hold under simultaneous requests; a failing limiter refuses everything', async () => {
  const hits = await Promise.all(Array.from({ length: 40 }, () => db.rpc<boolean>('careers_apply_limit_hit', { p_bucket: `test_parallel:${'a'.repeat(64)}`, p_window: '1 hour', p_max: 25 })));
  eq(hits.filter(Boolean).length, 25, 'forty simultaneous hits against a limit of 25 (carries test 20, isolated database)');
  const limited: Deps = { ...base, cfg: { ...cfg, limits: { ...cfg.limits, start_origin: { window: '10 minutes', max: 6 } } } };
  const before = Number(sql(`select count(*) from public.careers_upload_intents`));
  const rs = await Promise.all(Array.from({ length: 30 }, () => call({ action: 'start', slug: 'fictional-open', turnstile_token: 'ok' }, limited, '203.0.113.77')));
  eq([rs.filter((r) => r.body['ok']).length, rs.filter((r) => r.status === 429).length], [6, 24], 'thirty simultaneous starts from one origin, limit 6');
  eq(Number(sql(`select count(*) from public.careers_upload_intents`)) - before, 6, 'attempts created');
  eq(code(await call({ action: 'start', slug: 'fictional-open', turnstile_token: 'ok' }, limited, '203.0.113.78')), 'ok', 'another origin is not affected');
  eq(sql(`select count(*) from public.careers_apply_limits where bucket !~ '^[a-z_]+:[0-9a-f]{64}$' or bucket like '%203.0.113%'`), '0', 'no address is stored');
  const down: Deps = { ...base, db: { ...db, rpc: (fn, args) => (fn === 'careers_apply_limit_hit' ? Promise.reject(new Error('down')) : db.rpc(fn, args)) } };
  const n = sql(`select count(*) from public.careers_upload_intents`);
  eq([code(await call({ action: 'start', slug: 'fictional-open', turnstile_token: 'ok' }, down)), code(await call({ action: 'context', slug: 'fictional-open', language: 'en' }, down)), code(await fin(await begin(), {}, down))], ['503 temporary', '503 temporary', '503 temporary'], 'limiter unavailable');
  eq(Number(sql(`select count(*) from public.careers_upload_intents`)) - Number(n), 1, 'only the attempt opened by the working path');
  const strict: Deps = { ...base, cfg: { ...cfg, limits: { ...cfg.limits, invalid_origin: { window: '10 minutes', max: 3 } } } };
  const bad = []; for (let i = 0; i < 5; i++) bad.push(code(await call('not json', strict, '203.0.113.90')));
  eq(bad, ['422 invalid', '422 invalid', '422 invalid', '429 rate_limited', '429 rate_limited'], 'repeated invalid requests');
});
await check('B05 too many unfinished uploads: further attempts are refused until some finish or lapse', async () => {
  const tight: Deps = { ...base, cfg: { ...cfg, maxOpenPerJob: 3 } };
  const rs = await Promise.all(Array.from({ length: 8 }, () => call({ action: 'start', slug: 'fictional-busy', turnstile_token: 'ok' }, tight)));
  eq([rs.filter((r) => r.body['ok']).length, rs.filter((r) => r.body['code'] === 'busy').length], [3, 5], 'eight simultaneous starts, cap 3');
  eq(code(await call({ action: 'start', slug: 'fictional-open', turnstile_token: 'ok' }, { ...base, cfg: { ...cfg, maxOpenTotal: 2 } })), '503 busy', 'total cap');
});
// ---------- Document release foundation (inspection service MOCKED, file store MOCKED, database real) ----------
const scanner = (make: (req: InspectionRequest) => unknown): Scanner => ({ inspect: async (req) => make(req) });
// A stand-in answer in the reviewed contract (policy 1.1.0): reasons, signature build time and the retryable flag are consistent with the two results.
const sigs = (ageHours = 3, version = '28214') => ({ version, built_at: new Date(Date.now() - ageHours * 3600_000).toISOString(), age_hours: ageHours });
const answer = (req: InspectionRequest, pi = 'passed', ms = 'clean', over: Record<string, unknown> = {}) => ({ request_id: req.request_id, document_id: req.document_id, sha256: req.sha256, size_bytes: req.size_bytes, processed_at: new Date().toISOString(),
  policy_version: '1.1.0', retryable: pi === 'error' || ms === 'error',
  pdf_inspection: { result: pi, engine: 'sync-pdf-policy/1.1.0 qpdf-test', reasons: pi === 'rejected' ? ['javascript'] : pi === 'error' ? ['inspection_failed'] : [] },
  malware_scan: { result: ms, engine: 'clamav-test', ...(ms === 'error' ? { code: 'scan_failed' } : {}), signatures: sigs() }, ...over });
const docDeps = (s: Scanner | null) => ({ db, store, scanner: s, quarantineBucket: cfg.quarantineBucket, releasedBucket: cfg.releasedBucket, maxBytes: cfg.maxBytes, log: () => {}, uuid: () => randomUUID() });
async function submitted(text: string) {
  const a = await begin('fictional-open', base, pdf(text)); const r = await fin(a);
  const row = sql(`select d.id||'|'||d.storage_path||'|'||d.sha256||'|'||d.size_bytes||'|'||d.application_id from public.careers_application_documents d join public.careers_applications a on a.id=d.application_id where a.reference='${r.body['reference']}'`).split('|');
  return { id: row[0]!, storage_path: row[1]!, sha256: row[2]!, size_bytes: Number(row[3]), application_id: row[4]! };
}
const state = (id: string) => sql(`select concat_ws('|', inspection_status, scan_status, bucket, (released_at is not null), coalesce(scan_last_error_code,'-')) from public.careers_application_documents where id='${id}'`);
const inBuckets = (p: string) => [store.objects.has(`careers-cv-quarantine/${p}`), store.objects.has(`careers-cv/${p}`)];
await check('D01 [mock scanner] both checks passed for the same document: released, byte for byte', async () => {
  const d = await submitted('D01'); eq(await processDocument(docDeps(scanner((q) => answer(q))), d), 'released', 'outcome');
  eq([state(d.id), inBuckets(d.storage_path)], ['passed|clean|careers-cv|t|-', [false, true]], 'state');
  eq(await sha256Hex(store.objects.get(`careers-cv/${d.storage_path}`)!), d.sha256, 'released bytes');
  eq(await processDocument(docDeps(scanner((q) => answer(q, 'rejected', 'infected'))), d), 'retry', 'a later contradicting answer cannot change a release');
  eq(state(d.id), 'passed|clean|careers-cv|t|-', 'state unchanged');
});
await check('D02 [mock scanner] one check missing, failed, timed out, unknown or malformed: never released', async () => {
  const variants: Array<[string, Scanner, string]> = [
    ['inspection passed, scan error', scanner((q) => answer(q, 'passed', 'error')), 'pending|failed'], ['scan clean, inspection error', scanner((q) => answer(q, 'error', 'clean')), 'pending|failed'],
    ['scanner unreachable', { inspect: async () => { throw new Error('timeout'); } }, 'pending|failed'], ['unknown values', scanner((q) => answer(q, 'fine', 'probably')), 'pending|failed'],
    ['not an object', scanner(() => 'OK'), 'pending|failed'], ['parts missing', scanner((q) => ({ request_id: q.request_id, document_id: q.document_id, sha256: q.sha256, size_bytes: q.size_bytes, ok: true })), 'pending|failed'],
    ['single success flag only', scanner((q) => ({ ...answer(q), pdf_inspection: undefined, malware_scan: undefined, success: true })), 'pending|failed'],
    ['stale signatures', scanner((q) => answer(q, 'passed', 'clean', { malware_scan: { result: 'clean', engine: 'clamav-test', signatures: { version: '1', age_hours: 400 } } })), 'pending|failed'],
    ['signature age not stated', scanner((q) => answer(q, 'passed', 'clean', { malware_scan: { result: 'clean', engine: 'clamav-test' } })), 'pending|failed'],
    ['answer for another document', scanner((q) => answer({ ...q, document_id: randomUUID() })), 'pending|failed'], ['answer for another request', scanner((q) => answer({ ...q, request_id: randomUUID() })), 'pending|failed'],
    ['answer for other bytes', scanner((q) => answer({ ...q, sha256: 'e'.repeat(64) })), 'pending|failed'], ['engine not named', scanner((q) => answer(q, 'passed', 'clean', { pdf_inspection: { result: 'passed', engine: '' } })), 'pending|failed'],
  ];
  for (const [name, s, want] of variants) {
    const d = await submitted(`D02 ${name}`); const out = await processDocument(docDeps(s), d);
    eq([out, state(d.id).split('|').slice(0, 4).join('|'), inBuckets(d.storage_path)], ['retry', `${want}|careers-cv-quarantine|f`, [true, false]], name);
  }
  const d = await submitted('D02 none'); eq([await processDocument(docDeps(null), d), state(d.id)], ['skipped', 'pending|pending|careers-cv-quarantine|f|-'], 'no scanner configured');
});
await check('D03 [mock scanner] rejected or infected: blocked, kept in quarantine, the application is not rejected', async () => {
  const a = await submitted('D03 a'); eq([await processDocument(docDeps(scanner((q) => answer(q, 'rejected', 'clean'))), a), state(a.id), inBuckets(a.storage_path)], ['blocked', 'rejected|clean|careers-cv-quarantine|f|-', [true, false]], 'rejected');
  const b = await submitted('D03 b'); eq([await processDocument(docDeps(scanner((q) => answer(q, 'passed', 'infected'))), b), state(b.id), inBuckets(b.storage_path)], ['blocked', 'passed|infected|careers-cv-quarantine|f|-', [true, false]], 'infected');
  eq(sql(`select string_agg(status, ',') from public.careers_applications where id in ('${a.application_id}','${b.application_id}')`), 'new,new', 'recruitment status untouched');
  const seen = await (await as(EDITOR)(`/careers_application_documents?select=inspection_status,scan_status,released_at&id=in.(${a.id},${b.id})&order=created_at`)).json();
  eq(seen, [{ inspection_status: 'rejected', scan_status: 'clean', released_at: null }, { inspection_status: 'passed', scan_status: 'infected', released_at: null }], 'what a recruiter sees (follow-up flag)');
  eq((await as(EDITOR)(`/careers_application_documents?select=storage_path,sha256&id=eq.${a.id}`)).status >= 400, true, 'location and checksum stay hidden from staff');
});
await check('D04 [mock scanner] bytes changed after submission: blocked with a checksum mismatch, whatever the scanner says', async () => {
  const d = await submitted('D04'); store.objects.set(`careers-cv-quarantine/${d.storage_path}`, pdf('D04 swapped'));
  eq([await processDocument(docDeps(scanner((q) => answer(q))), d), state(d.id), inBuckets(d.storage_path)], ['blocked', 'pending|failed|careers-cv-quarantine|f|checksum_mismatch', [true, false]], 'tampered');
  // unauthorized result submission: staff, a signed-in outsider and an anonymous caller cannot record a result or release
  for (const who of [ADMIN, EDITOR, OUTSIDER, null]) {
    const r = await as(who)('/rpc/careers_record_document_checks', { method: 'POST', body: JSON.stringify({ p_document: d.id, p_sha256: d.sha256, p_inspection: 'passed', p_inspection_engine: 'x', p_scan: 'clean', p_scan_engine: 'x' }) });
    if (r.status < 400) throw new Error(`result accepted from ${who}`);
    const u = await as(who)(`/careers_application_documents?id=eq.${d.id}`, { method: 'PATCH', body: JSON.stringify({ bucket: 'careers-cv', released_at: new Date().toISOString() }) });
    if (u.status < 400) throw new Error(`direct release accepted from ${who}`);
  }
});
await check('D05 [mock scanner] the inspection queue: bounded, leased, releases only complete results', async () => {
  sql(`update public.careers_application_documents set scan_next_attempt_at=now()+interval '1 day' where released_at is null`, 'service_role');   // park earlier fixtures
  const good = await submitted('D05 good'), bad = await submitted('D05 bad');
  const h = { ...docDeps(scanner((q) => answer(q, 'passed', q.document_id === bad.id ? 'error' : 'clean'))), nowMs: () => Date.now() };
  const [r1, r2] = await Promise.all([inspectPendingDocuments(h), inspectPendingDocuments(h)]);
  eq([[r1.ran, r2.ran].sort(), r1.processed + r2.processed, r1.failed + r2.failed], [[false, true], 1, 1], 'one run, one released, one to retry');
  eq([state(good.id), state(bad.id)], ['passed|clean|careers-cv|t|-', 'pending|failed|careers-cv-quarantine|f|scanner_error'], 'states');
  eq((await inspectPendingDocuments(h)).processed, 0, 'the failed scan waits for its back-off; nothing is processed twice');
});
await check('D06 [mock scanner] a partial result or an interrupted release is picked up again; a re-used quarantine location is swept', async () => {
  sql(`update public.careers_application_documents set scan_next_attempt_at=now()+interval '1 day' where released_at is null`, 'service_role');
  const partial = await submitted('D06 partial'), stuck = await submitted('D06 stuck'); let calls = 0;
  eq(await processDocument(docDeps(scanner((q) => answer(q, 'error', 'clean'))), partial), 'retry', 'inspection missing');
  const failing: Store = { download: (b, p, m) => store.download(b, p, m), remove: (b, p) => store.remove(b, p), signUpload: (b, p) => store.signUpload(b, p),
    put: async (b, p, bytes) => { await store.put(b, p, bytes.subarray(0, 10)); throw new Error('interrupted'); } };   // leaves a broken copy behind
  let threw = false; try { await processDocument({ ...docDeps(scanner((q) => answer(q))), store: failing }, stuck); } catch { threw = true; }
  eq([threw, state(partial.id), state(stuck.id), inBuckets(stuck.storage_path)], [true, 'pending|failed|careers-cv-quarantine|f|scanner_error', 'passed|clean|careers-cv-quarantine|f|-', [true, true]], 'states before the queue runs');
  sql(`update public.careers_application_documents set scan_status='pending', scan_next_attempt_at=now() where id='${partial.id}'`, 'service_role');   // queued again, as the next run would after the back-off
  const h = { ...docDeps(scanner((q) => { calls += 1; return answer(q); })), nowMs: () => Date.now() };
  const r = await inspectPendingDocuments(h);
  eq([r.processed, r.failed, calls, state(partial.id), state(stuck.id), inBuckets(partial.storage_path), inBuckets(stuck.storage_path)], [2, 0, 1, 'passed|clean|careers-cv|t|-', 'passed|clean|careers-cv|t|-', [false, true], [false, true]], 'both released; the scanner was asked once');
  eq(await sha256Hex(store.objects.get(`careers-cv/${stuck.storage_path}`)!), stuck.sha256, 'the broken copy was replaced by the verified bytes');
  // after release the old quarantine location is written again through the still-valid signed address
  store.objects.set(`careers-cv-quarantine/${stuck.storage_path}`, pdf('late upload after release'));
  sql(`update public.careers_upload_intents set created_at=now()-interval '3 hours' where storage_path in ('${stuck.storage_path}','${partial.storage_path}')`);
  const pending = await submitted('D06 still pending'); sql(`update public.careers_upload_intents set created_at=now()-interval '3 hours' where storage_path='${pending.storage_path}'`);
  await cleanupAbandonedUploads({ db, store, quarantineBucket: cfg.quarantineBucket, log: () => {}, nowMs: () => Date.now() });
  eq([inBuckets(stuck.storage_path), inBuckets(pending.storage_path)], [[false, true], [true, false]], 'orphan swept; a document still in quarantine keeps its file');
});
await check('D07 [mock scanner, Migration D] results of different inspections never combine; a later negative result replaces an unreleased pair; nothing is released on a disagreement', async () => {
  const requeue = (id: string) => sql(`update public.careers_application_documents set scan_status='pending' where id='${id}' and scan_status='failed'`, 'service_role');
  const attempts = (id: string) => sql(`select scan_attempts from public.careers_application_documents where id='${id}'`);
  // passed + error, then rejected + clean
  const a = await submitted('D07 a'); eq(await processDocument(docDeps(scanner((q) => answer(q, 'passed', 'error'))), a), 'retry', 'a: first inspection incomplete'); requeue(a.id);
  eq([await processDocument(docDeps(scanner((q) => answer(q, 'rejected', 'clean'))), a), state(a.id), inBuckets(a.storage_path)], ['blocked', 'rejected|clean|careers-cv-quarantine|f|-', [true, false]], 'a: the rejection of the second inspection stands');
  // error + clean, then passed + infected
  const b = await submitted('D07 b'); eq(await processDocument(docDeps(scanner((q) => answer(q, 'error', 'clean'))), b), 'retry', 'b: first inspection incomplete'); requeue(b.id);
  eq([await processDocument(docDeps(scanner((q) => answer(q, 'passed', 'infected'))), b), state(b.id), inBuckets(b.storage_path)], ['blocked', 'passed|infected|careers-cv-quarantine|f|-', [true, false]], 'b: the infection of the second inspection stands');
  // halves of three inspections: nothing is stored or released, every attempt is counted; one complete inspection releases
  const c = await submitted('D07 c');
  for (const [i, m] of [['passed', 'error'], ['error', 'clean'], ['passed', 'error']] as Array<[string, string]>) { eq(await processDocument(docDeps(scanner((q) => answer(q, i, m))), c), 'retry', `c: ${i}+${m}`); requeue(c.id); }
  eq([state(c.id), attempts(c.id), inBuckets(c.storage_path)], ['pending|pending|careers-cv-quarantine|f|scanner_error', '3', [true, false]], 'c: three halves, no result stored, three attempts');
  eq([await processDocument(docDeps(scanner((q) => answer(q))), c), state(c.id)], ['released', 'passed|clean|careers-cv|t|-'], 'c: one complete inspection releases');
  // A stored pair whose release was interrupted. This code then believes the pair is 25 hours old and inspects again.
  const LATER = () => Date.now() + 25 * 3600_000, stamp = () => new Date(LATER()).toISOString();
  const interrupted = async (text: string) => {
    const d = await submitted(text); const failing: Store = { download: (x, p, m) => store.download(x, p, m), remove: (x, p) => store.remove(x, p), signUpload: (x, p) => store.signUpload(x, p), put: async () => { throw new Error('interrupted'); } };
    try { await processDocument({ ...docDeps(scanner((q) => answer(q))), store: failing }, d); } catch { /* both results stored, release not completed */ }
    eq(state(d.id), 'passed|clean|careers-cv-quarantine|f|-', `${text}: pair stored, not released`);
    return { ...d, inspection_status: 'passed', scan_status: 'clean', inspected_at: new Date().toISOString(), scanned_at: new Date().toISOString() };
  };
  const later = (sc: Scanner) => ({ ...docDeps(sc), nowMs: LATER });
  const e = await interrupted('D07 e'); let asked = 0;
  eq([await processDocument(later(scanner((q) => { asked += 1; return answer(q, 'rejected', 'infected', { processed_at: stamp() }); })), e), asked, state(e.id), inBuckets(e.storage_path)], ['blocked', 1, 'rejected|infected|careers-cv-quarantine|f|-', [true, false]], 'e: the fresh negative verdict replaces the stored pair');
  eq(sql(`select string_agg(event_type, ',' order by event_type) from public.careers_application_events where application_id='${e.application_id}' and event_type like 'document_%'`),
    'document_inspection_passed,document_inspection_rejected,document_received,document_scan_clean,document_scan_infected', 'e: history shows the stored pair and both replacing results');
  const f = await interrupted('D07 f');
  eq([await processDocument(later(scanner((q) => answer(q, 'passed', 'error', { processed_at: stamp() }))), f), state(f.id), attempts(f.id), inBuckets(f.storage_path)], ['retry', 'passed|clean|careers-cv-quarantine|f|-', '2', [true, false]], 'f: an incomplete fresh inspection releases nothing; the attempt is counted');
  const g = await interrupted('D07 g');
  const freshSigs = { version: '28215', built_at: new Date(LATER() - 2 * 3600_000).toISOString(), age_hours: 2 };
  eq([await processDocument(later(scanner((q) => answer(q, 'passed', 'clean', { processed_at: stamp(), malware_scan: { result: 'clean', engine: 'clamav-test', signatures: freshSigs } }))), g), state(g.id), inBuckets(g.storage_path)], ['released', 'passed|clean|careers-cv|t|-', [false, true]], 'g: a complete fresh inspection releases');
  // the database refuses direct partial writes from the backend key too
  const h = await submitted('D07 h');
  let refused = false; try { await db.update('careers_application_documents', `id=eq.${h.id}`, { inspection_status: 'passed', inspection_engine: 'x', inspection_sha256: h.sha256 }); } catch { refused = true; }
  eq([refused, state(h.id)], [true, 'pending|pending|careers-cv-quarantine|f|-'], 'h: half a pair written directly with the backend key is refused');
});
// ---------- Database rules under real concurrency (separate connections) ----------
await check('C01 ten simultaneous uses of one download grant: exactly one succeeds; direct writes are refused (carries test 39, isolated database)', async () => {
  const d = await submitted('C01'); await processDocument(docDeps(scanner((q) => answer(q))), d);
  const token = randomBytes(32).toString('hex');
  const grant = sql(`insert into public.careers_download_grants(document_id,application_id,actor_user_id,token_sha256,expires_at) values('${d.id}','${d.application_id}','${EDITOR}','${await sha256Hex(token)}',now()+interval '60 seconds') returning id`, 'service_role');
  for (const who of [EDITOR, ADMIN, null]) if ((await as(who)(`/careers_download_grants?id=eq.${grant}`, { method: 'PATCH', body: JSON.stringify({ used_at: new Date().toISOString() }) })).status < 400) throw new Error(`direct use accepted from ${who}`);
  const use = (who: string | null, t = token) => as(who)('/rpc/careers_use_download_grant', { method: 'POST', body: JSON.stringify({ p_token: t }) }).then(async (r) => (r.ok ? (await r.json()).ok : `http ${r.status}`));
  eq([await use(ADMIN), await use(OUTSIDER), await use(EDITOR, grant), (await use(null)) !== true], [false, false, false, true], 'other staff, outsider, grant id instead of token, anonymous');
  const rs = await Promise.all(Array.from({ length: 10 }, () => use(EDITOR)));
  eq(rs.filter((x) => x === true).length, 1, `successes (${rs.join(',')})`);
  eq(sql(`select count(*) from public.careers_application_events where application_id='${d.application_id}' and event_type='cv_download_started'`), '1', 'one download recorded');
  const svc = await fetch(`${REST}/rpc/careers_use_download_grant`, { method: 'POST', headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${jwt('service_role')}` }, body: JSON.stringify({ p_token: token }) });
  eq(svc.status >= 400, true, 'the backend key cannot use a grant');
});
await check('C02 two opposite candidate merges at the same moment never form a loop', async () => {
  for (let i = 0; i < 6; i++) {
    const [a, b] = sql(`insert into public.careers_candidates(first_name,email) values('A','m${i}a@example.invalid'),('B','m${i}b@example.invalid') returning id`, 'service_role').split('\n');
    await Promise.all([as(ADMIN)(`/careers_candidates?id=eq.${a}`, { method: 'PATCH', body: JSON.stringify({ merged_into: b }) }), as(ADMIN)(`/careers_candidates?id=eq.${b}`, { method: 'PATCH', body: JSON.stringify({ merged_into: a }) })]);
  }
  eq(sql(`select count(*) from public.careers_candidates c join public.careers_candidates t on t.id=c.merged_into where t.merged_into is not null`), '0', 'chains or loops');
});
await check('C03 backend functions are closed to staff, outsiders and anonymous callers', async () => {
  for (const who of [ADMIN, EDITOR, OUTSIDER, null]) for (const [fn, args] of [['careers_upload_intent_open', { p_slug: 'fictional-open', p_token_sha256: 'a'.repeat(64), p_ttl: '15 minutes', p_max_open_job: 5, p_max_open_total: 5 }],
    ['careers_submit_application', { p_attempt: randomUUID(), p_token_sha256: 'a'.repeat(64), p_payload: {}, p_file: {} }]] as const) {
    if ((await as(who)(`/rpc/${fn}`, { method: 'POST', body: JSON.stringify(args) })).status < 400) throw new Error(`${fn} callable by ${who}`);
  }
  for (const t of ['careers_upload_intents', 'careers_apply_limits']) if ((await as(ADMIN)(`/${t}?select=*`)).status < 400) throw new Error(`${t} readable by staff`);
});
// ---------- Contract with the existing form ----------
await check('F01 server field rules agree with the form rules; file names are made safe', async () => {
  const samples: Array<Partial<ApplicationValues>> = [{}, { firstName: '' }, { firstName: '李 雷' }, { lastName: 'x<y' }, { email: 'a@b' }, { email: 'a@b.co' }, { phone: '12' }, { phone: '+41 (44) 123-45-67 ext. 12' }, { location: 'x'.repeat(160) },
    { location: 'x'.repeat(161) }, { position: 'x'.repeat(161) }, { linkedin: 'http://linkedin.com/in/x' }, { linkedin: 'https://mx.linkedin.com/in/ana' }, { comments: 'x'.repeat(2000) }, { comments: 'x'.repeat(2001) }, { email: `${'e'.repeat(250)}@x.org` }];
  const good: ApplicationValues = { ...emptyValues, firstName: 'Ana', lastName: 'Ficticia', email: 'ana@example.org', phone: '+52 55 0000 0000', location: 'Puebla', position: 'Role' };
  const map: Record<string, string> = { firstName: 'first_name', lastName: 'last_name', email: 'email', phone: 'phone', location: 'location', position: 'position', linkedin: 'linkedin_url', comments: 'comments' };
  for (const s of samples) {
    const v = { ...good, ...s }; const client = Object.keys(validateApplication(v, { name: 'cv.pdf', size: 10, type: 'application/pdf' }, true)).map((k) => map[k]).sort();
    const r = validateFields({ first_name: v.firstName, last_name: v.lastName, email: v.email, phone: v.phone, location: v.location, position: v.position, linkedin_url: v.linkedin, comments: v.comments });
    eq(r.ok ? [] : [...r.fields].sort(), client, JSON.stringify(s).slice(0, 60));
  }
  eq(['../../etc/passwd', 'C:\\Users\\Ana\\CV final.PDF', 'cv\u0000\u202e.pdf', '', '....', 'a'.repeat(400) + '.pdf', 'María José – CV (2026).pdf'].map(sanitizeFilename),
    ['passwd.pdf', 'CV final.pdf', 'cv.pdf', 'cv.pdf', 'cv.pdf', `${'a'.repeat(200)}.pdf`, 'María José – CV (2026).pdf'], 'file names');
});

// ---------- Independent review corrections, Migration C revision 2 (separate connections, real waits) ----------
const sqlAsync = async (q: string, role = 'service_role') => {
  const p = Bun.spawn(['psql', '-h', '/tmp/careers-sql', '-p', '5499', '-U', 'postgres', '-Atq', '-v', 'ON_ERROR_STOP=1', '-c', `set role ${role}; ${q}`], { stdout: 'pipe', stderr: 'pipe' });
  const [out, err, exit] = await Promise.all([new Response(p.stdout).text(), new Response(p.stderr).text(), p.exited]);
  return exit === 0 ? out.trim() : `refused: ${err.trim().slice(0, 140)}`;
};
const pause = (ms: number) => new Promise((r) => setTimeout(r, ms));
const house = { db, store, quarantineBucket: cfg.quarantineBucket, log: () => {}, nowMs: () => Date.now() };
const key = (url: string) => url.replace('mem://', '');
await check('R01a finished, refused, removed and lapsed attempts all count until their upload address can no longer be used [mock store]', async () => {
  sql(`update public.careers_upload_intents set created_at=now()-interval '3 hours'`);
  const tight: Deps = { ...base, cfg: { ...cfg, maxOpenPerJob: 4 } }, mine = `job_id=(select id from public.careers_jobs where slug='fictional-busy')`;
  const done = await begin('fictional-busy', tight); eq(code(await fin(done)), 'ok', 'finished');
  const bad = await begin('fictional-busy', tight, new TextEncoder().encode('not a pdf')); eq((await fin(bad)).body['code'], 'cv_invalid', 'refused');
  const gone = await begin('fictional-busy', tight, null); sql(`update public.careers_upload_intents set removed_at=now() where id='${gone.attempt_id}'`);
  const late = await begin('fictional-busy', tight, null); sql(`update public.careers_upload_intents set expires_at=now()-interval '1 minute' where id='${late.attempt_id}'`);
  const start = async () => { const r = await call({ action: 'start', slug: 'fictional-busy', turnstile_token: 'ok' }, tight); return r.body['ok'] ? 'opened' : r.body['code']; };
  eq(await start(), 'busy', 'four addresses outstanding');
  eq(store.browserUpload(bad.url, pdf('late arrival')), 200, 'the refused attempt\'s address still accepts a file');
  sql(`update public.careers_upload_intents set created_at=now()-interval '134 minutes' where ${mine} and created_at > now()-interval '2 hours'`);
  eq(await start(), 'busy', 'still usable after 134 minutes');
  sql(`update public.careers_upload_intents set created_at=now()-interval '136 minutes' where ${mine} and created_at > now()-interval '170 minutes'`);
  eq(await start(), 'opened', 'no longer usable after 136 minutes');
  await cleanupAbandonedUploads(house);
  eq([store.objects.has(key(bad.url)), store.objects.has(key(done.url))], [false, true], 'late arrival swept, accepted CV untouched');
});
await check('R01b cleanup and finalization of one attempt at the same moment: an accepted CV is never removed [mock store]', async () => {
  const won = { finalization: 0, cleanup: 0 };
  for (let i = 0; i < 12; i++) {
    const a = await begin();
    // Artificial: the database never lets an attempt be both this old and still valid; rewritten here to force the race.
    sql(`update public.careers_upload_intents set created_at=now()-interval '140 minutes', expires_at=now()+interval '5 minutes' where id='${a.attempt_id}'`);
    const [r] = i % 2 ? await Promise.all([fin(a), cleanupAbandonedUploads(house)]) : (await Promise.all([cleanupAbandonedUploads(house), fin(a)])).reverse() as [Awaited<ReturnType<typeof fin>>, unknown];   // both started in the same instant, in either order
    const apps = sql(`select count(*) from public.careers_applications a join public.careers_upload_intents i on i.idempotency_key=a.idempotency_key where i.id='${a.attempt_id}'`);
    if (r.body['ok']) { won.finalization += 1; eq([store.objects.has(key(a.url)), apps], [true, '1'], `accepted #${i}`); } else { won.cleanup += 1; eq([String(r.body['code']).replace('cv_missing', 'attempt_expired'), apps, store.objects.has(key(a.url))], ['attempt_expired', '0', false], `refused #${i}`); }
  }
  console.log(`note  R01b: finalization came first ${won.finalization} times, cleanup ${won.cleanup} times`);
  eq(won.finalization > 0 && won.cleanup > 0, true, 'both orders occurred');
});
await check('R04 a deadline that passes during a wait for a lock is enforced: attempt expiry and vacancy expiry', async () => {
  const a = await begin(), before = counts();
  sql(`update public.careers_upload_intents set expires_at=clock_timestamp()+interval '1500 milliseconds' where id='${a.attempt_id}'`);
  const hold = sqlAsync(`begin; select 1 from public.careers_upload_intents where id='${a.attempt_id}' for update; select pg_sleep(3); commit;`);
  await pause(400); const t0 = Date.now(), r = await fin(a); await hold;
  eq([r.body['code'], Date.now() - t0 > 1500, counts()], ['attempt_expired', true, before], 'attempt lapsed while waiting for its row');
  sql(`update public.careers_jobs set expires_at=null where slug='fictional-expiring'`, 'service_role');
  const b = await begin('fictional-expiring'), f = fields();
  sql(`update public.careers_jobs set expires_at=clock_timestamp()+interval '1500 milliseconds' where slug='fictional-expiring'`, 'service_role');
  const hold2 = sqlAsync(`begin; select pg_advisory_xact_lock(hashtextextended('careers_email:' || '${f.email}', 0)); select pg_sleep(3); commit;`);
  await pause(400); const t1 = Date.now(), r2 = await fin(b, { fields: f }); await hold2;
  eq([r2.body['code'], Date.now() - t1 > 1500, counts()], ['closed', true, before], 'vacancy expired while waiting for the email lock');
});
await check('R06 writes that race an erasure wait for it and are then refused; an authorization issued before it is dead [mock scanner]', async () => {
  const d = await submitted('R06'); await processDocument(docDeps(scanner((q) => answer(q))), d);
  const app = d.application_id, cand = sql(`select candidate_id from public.careers_applications where id='${app}'`), notice = NOTICE(), token = randomBytes(32).toString('hex');
  sql(`insert into public.careers_download_grants(document_id,application_id,actor_user_id,token_sha256,expires_at) values('${d.id}','${app}','${EDITOR}','${await sha256Hex(token)}',now()+interval '60 seconds')`, 'service_role');
  sql(`insert into public.careers_erasure_log(application_id,scope,reason) values('${app}','anonymized','data_request'); update public.careers_application_documents set deleted_at=now() where id='${d.id}'`, 'service_role');
  const erase = sqlAsync(`begin; update public.careers_applications set anonymized_at=now() where id='${app}'; select pg_sleep(1.5); commit;`);
  await pause(400); const t0 = Date.now();
  const racing = await Promise.all([
    as(EDITOR)('/careers_application_notes', { method: 'POST', body: JSON.stringify({ application_id: app, body: 'Fictional remark' }) }).then((r) => (r.ok ? 'written' : 'refused')),
    sqlAsync(`insert into public.careers_consents(application_id,purpose,action,notice_id,language) values('${app}','talent_pool','granted','${notice}','en')`),
    sqlAsync(`insert into public.careers_application_documents(application_id,storage_path,original_filename,detected_type,size_bytes,sha256) values('${app}','${randomUUID()}/${randomUUID()}','cv.pdf','pdf',10,repeat('d',64))`),
    sqlAsync(`insert into public.careers_download_grants(document_id,application_id,actor_user_id,token_sha256,expires_at) values('${d.id}','${app}','${EDITOR}',repeat('e',64),now()+interval '60 seconds')`),
    sqlAsync(`insert into public.careers_applications(job_id,candidate_id,submitted_first_name,repeat_of,source) select job_id,'${cand}','Ana','${app}','manual' from public.careers_applications where id='${app}'`),
  ]);
  eq([await erase, Date.now() - t0 > 700, ...racing.map((x) => x.slice(0, 7))], ['', true, 'refused', 'refused', 'refused', 'refused', 'refused'], `racing writes (${racing.join(' / ').slice(0, 300)})`);
  const used = await as(EDITOR)('/rpc/careers_use_download_grant', { method: 'POST', body: JSON.stringify({ p_token: token }) }).then((r) => r.json());
  eq(used.ok, false, 'authorization issued before the erasure');
  eq(sql(`select concat_ws('|', coalesce(a.candidate_id::text,'no link'), (select count(*) from public.careers_application_events e where e.application_id=a.id and e.candidate_id is not null), (select count(*) from public.careers_consents c where c.application_id=a.id and c.candidate_id is not null),
    (select count(*) from public.careers_application_notes n where n.application_id=a.id), (select count(*) from public.careers_application_documents x where x.application_id=a.id and x.original_filename<>'[redacted]')) from public.careers_applications a where a.id='${app}'`), 'no link|0|0|0|0', 'after the erasure');
  // The person: a new link that races the erasure of a candidate waits and is refused.
  sql(`insert into public.careers_erasure_log(candidate_id,scope,reason) values('${cand}','anonymized','data_request')`, 'service_role');
  const eraseC = sqlAsync(`begin; update public.careers_candidates set anonymized_at=now() where id='${cand}'; select pg_sleep(1.5); commit;`);
  await pause(400);
  const link = await sqlAsync(`insert into public.careers_applications(job_id,candidate_id,submitted_first_name,source) select id,'${cand}','Ana','manual' from public.careers_jobs where slug='fictional-open'`);
  eq([await eraseC, link.slice(0, 7)], ['', 'refused'], `link during the erasure of a person (${link.slice(0, 160)})`);
});

await check('R07 a withdrawal recorded after or during an erasure never brings the candidate link back; the withdrawal is kept', async () => {
  const notice = NOTICE();
  const prep = async (t: string) => { const d = await submitted(t); const cand = sql(`select candidate_id from public.careers_applications where id='${d.application_id}'`);
    sql(`insert into public.careers_erasure_log(application_id,scope,reason) values('${d.application_id}','anonymized','data_request'); update public.careers_application_documents set deleted_at=now() where id='${d.id}'`, 'service_role'); return { app: d.application_id, cand }; };
  const withdraw = (app: string, cand: string | null) => as(ADMIN)('/careers_consents', { method: 'POST', body: JSON.stringify({ application_id: app, candidate_id: cand, purpose: 'recruitment', action: 'withdrawn', notice_id: notice, language: 'en', provenance: 'staff_recorded' }) })
    .then(async (r) => (r.ok ? ((await r.json())[0].candidate_id ?? 'no candidate') : `refused ${r.status}`));
  const rows = (app: string) => sql(`select concat_ws('|', count(*) filter (where candidate_id is not null), count(*) filter (where action='withdrawn'), count(*) filter (where action<>'withdrawn')) from public.careers_consents where application_id='${app}'`);
  // erasure in progress, then the withdrawal
  const x = await prep('R07a'); eq(await withdraw(x.app, x.cand), x.cand, 'before any erasure the candidate is recorded');
  const erase = sqlAsync(`begin; update public.careers_applications set anonymized_at=now() where id='${x.app}'; select pg_sleep(1.5); commit;`);
  await pause(400); const t0 = Date.now(), w = await withdraw(x.app, x.cand);
  eq([await erase, w, Date.now() - t0 > 700, rows(x.app)], ['', 'no candidate', true, '0|2|2'], 'withdrawal during an erasure');
  eq([await withdraw(x.app, x.cand), await withdraw(x.app, null), rows(x.app)], ['no candidate', 'no candidate', '0|4|2'], 'withdrawals after the erasure');
  // withdrawal in progress, then the erasure
  const y = await prep('R07b');
  const hold = sqlAsync(`begin; insert into public.careers_consents(application_id,candidate_id,purpose,action,notice_id,language) values('${y.app}','${y.cand}','recruitment','withdrawn','${notice}','en'); select pg_sleep(1.5); commit;`);
  await pause(400); const t1 = Date.now(), e = await sqlAsync(`update public.careers_applications set anonymized_at=now() where id='${y.app}'`);
  eq([await hold, e, Date.now() - t1 > 700, rows(y.app)], ['', '', true, '0|1|2'], 'erasure during a withdrawal');
});
await check('R08 a privacy notice that takes effect during the wait for the email lock: notice_changed, nothing written; the new notice is then accepted', async () => {
  const a = await begin(), f = fields(), before = counts(), old = NOTICE();
  const hold = sqlAsync(`begin; select pg_advisory_xact_lock(hashtextextended('careers_email:' || '${f.email}', 0)); select pg_sleep(3); commit;`);
  await pause(400); const t0 = Date.now(), pending = fin(a, { fields: f });   // presents the notice in force at this moment
  await pause(700);
  sql(`insert into public.careers_privacy_notices(version, language, effective_from, content_sha256, public_url) values('TEST-R08','en',now(),repeat('b',64),'https://example.invalid/privacy')`);
  const r = await pending; await hold;
  eq([r.body['code'], Date.now() - t0 > 1500, counts(), NOTICE() !== old], ['notice_changed', true, before, true], 'notice changed while waiting');
  eq([code(await fin(a, { fields: f, notice_id: old })), counts()], ['409 notice_changed', before], 'the superseded notice stays refused');
  eq(code(await fin(a, { fields: f })), 'ok', 'the notice now in force is accepted');
});

// ---------------------------------------------------------------------------------------------------------------
// Stage 4.2B: private inspection service integration, identity token, caller address. Fictional data only.
const { generateKeyPairSync, createVerify } = await import('node:crypto');
const { readFileSync, existsSync } = await import('node:fs');
const { trustedCallerAddress } = await import('../../../supabase/staged-functions/_shared/careers/address.ts');
const { googleIdToken } = await import('../../../supabase/staged-functions/_shared/careers/google.ts');
const { httpScanner } = await import('../../../supabase/staged-functions/_shared/careers/scanner.ts');
const hdr = (h: Record<string, string>) => (n: string) => h[n] ?? null;

await check('S01 caller address: only a valid platform header counts; missing, malformed or spoofed values give no address (request refused)', async () => {
  eq(trustedCallerAddress(hdr({ 'cf-connecting-ip': '203.0.113.7' })), '203.0.113.7', 'IPv4');
  eq(trustedCallerAddress(hdr({ 'cf-connecting-ip': ' 2001:DB8::1 ' })), '2001:db8:0:0:0:0:0:1', 'IPv6, trimmed, lower-cased, one canonical spelling');
  eq(trustedCallerAddress(hdr({ 'cf-connecting-ip': '::ffff:203.0.113.7' })), '203.0.113.7', 'IPv4-mapped is the IPv4 address');
  eq(trustedCallerAddress(hdr({ 'cf-connecting-ip': '203.0.113.7', 'x-forwarded-for': '198.51.100.9, 192.0.2.1' })), '203.0.113.7', 'x-forwarded-for is ignored when the platform header is present');
  const none: Array<[string, Record<string, string>]> = [['no header at all', {}], ['only x-forwarded-for (single)', { 'x-forwarded-for': '198.51.100.9' }], ['only x-forwarded-for (several)', { 'x-forwarded-for': '198.51.100.9, 192.0.2.1' }],
    ['only x-real-ip', { 'x-real-ip': '198.51.100.9' }], ['empty', { 'cf-connecting-ip': '' }], ['blank', { 'cf-connecting-ip': '   ' }], ['a list', { 'cf-connecting-ip': '203.0.113.7, 198.51.100.9' }], ['octet out of range', { 'cf-connecting-ip': '203.0.113.700' }],
    ['three octets', { 'cf-connecting-ip': '203.0.113' }], ['with port', { 'cf-connecting-ip': '203.0.113.7:443' }], ['host name', { 'cf-connecting-ip': 'localhost' }], ['word', { 'cf-connecting-ip': 'unknown' }],
    ['injection attempt', { 'cf-connecting-ip': "203.0.113.7'; drop table x;--" }], ['newline', { 'cf-connecting-ip': '203.0.113.7\n198.51.100.9' }], ['over-long', { 'cf-connecting-ip': '1'.repeat(200) }],
    ['bad IPv6 (two gaps)', { 'cf-connecting-ip': '2001::db8::1' }], ['bad IPv6 (nine groups)', { 'cf-connecting-ip': '1:2:3:4:5:6:7:8:9' }], ['bad IPv6 (long group)', { 'cf-connecting-ip': '2001:db8::12345' }], ['single colon', { 'cf-connecting-ip': ':' }]];
  for (const [name, h] of none) eq(trustedCallerAddress(hdr(h)), null, name);
  const src = readFileSync(new URL('../../../supabase/staged-functions/careers-apply/index.ts', import.meta.url), 'utf8');
  eq([/headers\.get\(['"]x-forwarded-for['"]\)/.test(src), /if \(!ip\) \{.*status: 503/.test(src), src.indexOf('if (!ip)') < src.indexOf('req.body?.getReader()')], [false, true, true], 'the endpoint refuses before reading the body and never reads x-forwarded-for');
});

const sa = generateKeyPairSync('rsa', { modulusLength: 2048 });   // generated for this run only; never a real credential
const saJson = JSON.stringify({ type: 'service_account', private_key_id: 'test-key-id', client_email: 'careers-scanner-invoker@fictional-project.iam.gserviceaccount.com', token_uri: 'https://attacker.invalid/token',
  private_key: sa.privateKey.export({ type: 'pkcs8', format: 'pem' }) });
const AUD = 'https://careers-scanner-abc123-uk.a.run.app';
const fakeIdToken = (aud: string, exp: number) => `${Buffer.from('{"alg":"RS256"}').toString('base64url')}.${Buffer.from(JSON.stringify({ aud, exp })).toString('base64url')}.c2ln`;
await check('S02 [mock Google endpoint, real signing] identity token: five-minute signed assertion for one audience, fixed token address, cached, refreshed, and every failure is a refusal without detail', async () => {
  let calls = 0, now = 1_800_000_000_000; const seen: Array<{ url: string; claims: Record<string, unknown>; verified: boolean; grant: string | null }> = [];
  const google = (async (url: string | URL | Request, init?: RequestInit) => {
    calls += 1; const body = init!.body as URLSearchParams; const assertion = body.get('assertion')!; const [h, c, sig] = assertion.split('.') as [string, string, string];
    const v = createVerify('RSA-SHA256'); v.update(`${h}.${c}`);
    seen.push({ url: String(url), claims: JSON.parse(Buffer.from(c, 'base64url').toString()), verified: v.verify(sa.publicKey, Buffer.from(sig, 'base64url')), grant: body.get('grant_type') });
    return new Response(JSON.stringify({ id_token: fakeIdToken(AUD, Math.floor(now / 1000) + 3600) }), { status: 200 });
  }) as typeof fetch;
  const token = googleIdToken(saJson, AUD, google, () => now);
  const t1 = await token(), t2 = await token(); const first = seen[0]!;
  eq([calls, t1 === t2, first.url, first.verified, first.grant, first.claims['aud'], first.claims['target_audience'], first.claims['iss'], first.claims['sub'], (first.claims['exp'] as number) - (first.claims['iat'] as number)],
    [1, true, 'https://oauth2.googleapis.com/token', true, 'urn:ietf:params:oauth:grant-type:jwt-bearer', 'https://oauth2.googleapis.com/token', AUD, 'careers-scanner-invoker@fictional-project.iam.gserviceaccount.com', 'careers-scanner-invoker@fictional-project.iam.gserviceaccount.com', 300], 'assertion');
  now += 56 * 60_000; await token(); eq(calls, 2, 'refreshed five minutes before expiry');
  const fails: Array<[string, () => Promise<string>]> = [
    ['token endpoint refuses', googleIdToken(saJson, AUD, (async () => new Response('{"error":"invalid_grant","error_description":"secret detail"}', { status: 400 })) as typeof fetch)],
    ['token endpoint unreachable', googleIdToken(saJson, AUD, (async () => { throw new Error('network down'); }) as typeof fetch)],
    ['token for another audience', googleIdToken(saJson, AUD, (async () => new Response(JSON.stringify({ id_token: fakeIdToken('https://other.a.run.app', 4_000_000_000) }))) as typeof fetch)],
    ['expired token returned', googleIdToken(saJson, AUD, (async () => new Response(JSON.stringify({ id_token: fakeIdToken(AUD, 1) }))) as typeof fetch)],
    ['access token instead of identity token', googleIdToken(saJson, AUD, (async () => new Response(JSON.stringify({ access_token: 'ya29.x' }))) as typeof fetch)],
    ['key is not JSON', googleIdToken('not json', AUD, google)], ['key without private key', googleIdToken(JSON.stringify({ client_email: 'a@b.iam.gserviceaccount.com' }), AUD, google)],
    ['key of a non-service account', googleIdToken(saJson.replace('.iam.gserviceaccount.com', '.example.invalid'), AUD, google)], ['audience is not an https origin', googleIdToken(saJson, 'http://x.run.app/path', google)]];
  for (const [name, f] of fails) { let msg = ''; try { await f(); msg = 'returned a token'; } catch (e) { msg = (e as Error).message; } eq(msg, 'scanner_auth_unavailable', name); }
});

await check('S03 [mock scanner] an answer that is old, post-dated, undated or without a signature version is never accepted as clean', async () => {
  const variants: Array<[string, Scanner, string]> = [
    ['answer produced an hour ago (replayed)', scanner((q) => answer(q, 'passed', 'clean', { processed_at: new Date(Date.now() - 3600_000).toISOString() })), 'pending|failed'],
    ['answer dated in the future', scanner((q) => answer(q, 'passed', 'clean', { processed_at: new Date(Date.now() + 3600_000).toISOString() })), 'pending|failed'],
    ['no timestamp', scanner((q) => answer(q, 'passed', 'clean', { processed_at: undefined })), 'pending|failed'], ['unreadable timestamp', scanner((q) => answer(q, 'passed', 'clean', { processed_at: 'yesterday' })), 'pending|failed'],
    ['signature version missing', scanner((q) => answer(q, 'passed', 'clean', { malware_scan: { result: 'clean', engine: 'ClamAV/1.5.5', signatures: { built_at: sigs(2).built_at, age_hours: 2 } } })), 'pending|failed'],
    ['signature version not a version', scanner((q) => answer(q, 'passed', 'clean', { malware_scan: { result: 'clean', engine: 'ClamAV/1.5.5', signatures: { ...sigs(2), version: 'x'.repeat(60) } } })), 'pending|failed'],
    ['negative signature age', scanner((q) => answer(q, 'passed', 'clean', { malware_scan: { result: 'clean', engine: 'ClamAV/1.5.5', signatures: { ...sigs(2), age_hours: -1 } } })), 'pending|failed'],
    ['signatures 48.5 hours old', scanner((q) => answer(q, 'passed', 'clean', { malware_scan: { result: 'clean', engine: 'ClamAV/1.5.5', signatures: sigs(48.5, '28215') } })), 'pending|failed']];
  for (const [name, s, expected] of variants) { const d = await submitted(`S03 ${name}`); eq([await processDocument(docDeps(s), d), state(d.id).split('|').slice(0, 4).join('|'), inBuckets(d.storage_path)], ['retry', `${expected}|careers-cv-quarantine|f`, [true, false]], name); }
  const ok = await submitted('S03 just under 48 h'); eq(await processDocument(docDeps(scanner((q) => answer(q, 'passed', 'clean', { malware_scan: { result: 'clean', engine: 'ClamAV/1.5.5', signatures: sigs(47.9, '28215') } }))), ok), 'released', '47.9 hours is still accepted');
});

await check('S04 [mock transport] the call carries bytes, checksum and two opaque identifiers only; refused, unauthenticated, slow or cold services release nothing and consume no extra attempt', async () => {
  const d = await submitted('S04 transport'); const sent: Array<{ url: string; headers: Record<string, string>; size: number; method: string }> = [];
  const transport = (status: number, body: (h: Record<string, string>) => unknown) => (async (url: string | URL | Request, init?: RequestInit) => {
    const h = init!.headers as Record<string, string>; sent.push({ url: String(url), headers: h, size: init!.body ? (init!.body as Uint8Array).length : 0, method: init!.method! });
    return new Response(JSON.stringify(body(h)), { status });
  }) as typeof fetch;
  const reply = (h: Record<string, string>) => answer({ request_id: h['X-Request-Id']!, document_id: h['X-Document-Id']!, sha256: h['X-Content-Sha256']!, size_bytes: d.size_bytes, bytes: new Uint8Array() });
  for (const [name, status] of [['platform refuses the caller (unauthenticated)', 401], ['platform refuses the caller (not permitted)', 403], ['service busy', 429], ['service warming up', 503], ['service error', 500]] as Array<[string, number]>) {
    // 429 and 503 are the service saying it cannot work right now (busy, loading, signatures unusable): nothing is recorded and no attempt is counted.
    const own = status === 429 || status === 503;
    const x = await submitted(`S04 ${name}`); eq([await processDocument(docDeps(httpScanner(AUD, async () => 'tok', transport(status, () => ({ error: 'x' })))), x), state(x.id), inBuckets(x.storage_path)],
      [own ? 'deferred' : 'retry', own ? 'pending|pending|careers-cv-quarantine|f|-' : 'pending|failed|careers-cv-quarantine|f|scanner_error', [true, false]], name);
  }
  const noToken = await submitted('S04 no token'); let reached = 0;
  eq([await processDocument(docDeps(httpScanner(AUD, async () => { throw new Error('scanner_auth_unavailable'); }, (async () => { reached += 1; return new Response('{}'); }) as typeof fetch)), noToken), state(noToken.id), reached], ['retry', 'pending|failed|careers-cv-quarantine|f|scanner_error', 0], 'no identity token: the document is never sent');
  sent.length = 0; eq(await processDocument(docDeps(httpScanner(AUD, async () => 'tok', transport(200, reply))), d), 'released', 'a complete answer through the transport');
  const call0 = sent[0]!; const names = Object.keys(call0.headers).sort();
  eq([call0.url, call0.method, call0.size, names, call0.headers['Authorization'], call0.headers['X-Document-Id'], call0.headers['X-Content-Sha256'], JSON.stringify(call0).includes('CV.pdf'), JSON.stringify(call0).includes('example.invalid')],
    [`${AUD}/v1/inspect`, 'POST', d.size_bytes, ['Authorization', 'Content-Type', 'X-Content-Sha256', 'X-Document-Id', 'X-Request-Id'], 'Bearer tok', d.id, d.sha256, false, false], 'request');
  // cold service: the queue waits for readiness and, without it, touches nothing
  const cold = await submitted('S04 cold'); const before = sql(`select scan_attempts||'|'||scan_next_attempt_at from public.careers_application_documents where id='${cold.id}'`); let inspected = 0;
  const notReady = httpScanner(AUD, async () => 'tok', (async (url: string | URL | Request) => { if (String(url).endsWith('/readyz')) return new Response('{"ready":false,"error":"warming"}', { status: 503 }); inspected += 1; return new Response('{}'); }) as typeof fetch, 1000, 300);
  const r = await inspectPendingDocuments({ ...docDeps(notReady), nowMs: () => Date.now() });
  eq([r.processed, r.failed, inspected, sql(`select scan_attempts||'|'||scan_next_attempt_at from public.careers_application_documents where id='${cold.id}'`), state(cold.id)], [0, 0, 0, before, 'pending|pending|careers-cv-quarantine|f|-'], 'service not ready');
  const denied = httpScanner(AUD, async () => 'tok', (async () => new Response('', { status: 403 })) as typeof fetch, 1000, 5000); const t0 = Date.now();
  eq([await denied.warm!(), Date.now() - t0 < 1000], [false, true], 'a refusal ends the wait at once');
  const ready = httpScanner(AUD, async () => 'tok', (async (url: string | URL | Request, init?: RequestInit) => String(url).endsWith('/readyz') ? new Response('{"ready":true}') : transport(200, reply)(url, init)) as typeof fetch);
  eq(await ready.warm!(), true, 'ready');
});

const REAL = process.env['REAL_SCANNER_URL'], CORPUS = process.env['SCANNER_CORPUS'];
if (REAL && CORPUS && existsSync(CORPUS)) {
  const real = httpScanner(REAL, async () => 'local-test-no-platform-authentication');
  const submitFile = async (path: string) => {
    const bytes = new Uint8Array(readFileSync(`${CORPUS}/${path}`)); const a = await begin('fictional-open', base, bytes); const r = await fin(a);
    if (!r.body['ok']) throw new Error(`${path}: finalize refused ${r.body['code']}`);
    const row = sql(`select d.id||'|'||d.storage_path||'|'||d.sha256||'|'||d.size_bytes||'|'||d.application_id from public.careers_application_documents d join public.careers_applications a on a.id=d.application_id where a.reference='${r.body['reference']}'`).split('|');
    return { id: row[0]!, storage_path: row[1]!, sha256: row[2]!, size_bytes: Number(row[3]), application_id: row[4]!, bytes };
  };
  const engines = (id: string) => sql(`select concat_ws(' || ', inspection_engine, scan_engine, inspection_sha256 = sha256, scan_sha256 = sha256) from public.careers_application_documents where id='${id}'`);
  const appStatus = (id: string) => sql(`select status from public.careers_applications where id='${id}'`);
  await check('S05 [REAL scanner: qpdf + ClamAV, local database] the staged backend releases a CV only on the real service\'s two results, byte for byte', async () => {
    eq(await real.warm!(), true, 'real service ready');
    for (const f of ['ok/rl-photo-jpeg.pdf', 'ok/scan-gray-jpeg-3p.pdf', 'ok/chromium-a4.pdf', 'ok/near-limit-10mb.pdf']) {
      const d = await submitFile(f); eq([await processDocument(docDeps(real), d), state(d.id), inBuckets(d.storage_path)], ['released', 'passed|clean|careers-cv|t|-', [false, true]], f);
      const out = store.objects.get(`careers-cv/${d.storage_path}`)!; eq([out.length, Buffer.compare(Buffer.from(out), Buffer.from(d.bytes))], [d.size_bytes, 0], `${f} released bytes are the submitted bytes`);
      const e = engines(d.id); if (!/^sync-pdf-policy\/1\.1\.0 qpdf\/[\d.]+ pikepdf\/[\d.]+ \|\| ClamAV\/[\d.]+\/\d+ \|\| t \|\| t$/.test(e)) throw new Error(`${f}: recorded engines "${e}"`);
    }
  });
  await check('S06 [REAL scanner] prohibited content, the antivirus test string, and bytes changed after submission stay in quarantine; the application itself is kept', async () => {
    const cases: Array<[string, string]> = [['bad/javascript--openaction.pdf', 'rejected|clean'], ['bad/embedded_file--attachment.pdf', 'rejected|clean'], ['bad/encrypted--user-password.pdf', 'rejected|clean'],
      ['bad/interactive_form--text-field.pdf', 'rejected|clean'], ['malware/eicar-in-plain-stream.pdf', 'passed|infected'], ['malware/eicar-attached-uncompressed.pdf', 'rejected|infected']];
    for (const [f, expected] of cases) {
      const d = await submitFile(f); eq([await processDocument(docDeps(real), d), state(d.id).split('|').slice(0, 4).join('|'), inBuckets(d.storage_path), appStatus(d.application_id)], ['blocked', `${expected}|careers-cv-quarantine|f`, [true, false], 'new'], f);
      eq(await processDocument(docDeps(real), d), 'blocked', `${f}: a second pass changes nothing`);
    }
    const t = await submitFile('ok/rl-links.pdf'); store.objects.set(`careers-cv-quarantine/${t.storage_path}`, new Uint8Array(readFileSync(`${CORPUS}/bad/javascript--openaction.pdf`)));
    eq([await processDocument(docDeps(real), t), state(t.id), inBuckets(t.storage_path)], ['blocked', 'pending|failed|careers-cv-quarantine|f|checksum_mismatch', [true, false]], 'bytes swapped in quarantine are never sent for release');
    const dup = await submitFile('ok/fpdf-text-link.pdf'); sql(`update public.careers_application_documents set scan_next_attempt_at = now() + interval '1 day' where id <> '${dup.id}' and released_at is null`);   // only this document is due
    const h = { ...docDeps(real), nowMs: () => Date.now() };
    const [a, b] = await Promise.all([inspectPendingDocuments(h), inspectPendingDocuments(h)]);
    eq([state(dup.id), [...store.objects.keys()].filter((k) => k.endsWith(dup.storage_path)).length, a.processed + b.processed >= 1], ['passed|clean|careers-cv|t|-', 1, true], 'two queue runs at once: one released copy');
  });
} else { console.log('NOT EXECUTED  S05, S06 [REAL scanner]: set REAL_SCANNER_URL and SCANNER_CORPUS'); }

const failed = results.filter((r) => !r[1]);
for (const [name, ok, detail] of results) console.log(`${ok ? 'PASS' : 'FAIL'}  ${name}${ok ? '' : `\n      ${detail}`}`);
console.log(`\n${results.length - failed.length} of ${results.length} passed`);
process.exit(failed.length ? 1 : 0);
