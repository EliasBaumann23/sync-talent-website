// Package 5, isolated. REAL: the local database (all installed migrations plus Migration D, real roles, row security,
// triggers) and the staged backend logic. MOCK: file store, backup store, mail provider, bot check, clock where stated.
// FICTIONAL data only. Run by run.sh after integration.ts, against the same local database.
import { createHmac, randomBytes, randomUUID } from 'node:crypto';
import { handleApply, type Deps } from '../../../supabase/staged-functions/_shared/careers/apply.ts';
import { backupCopies, backupDue, copyKey, exportName, exportProblems, ledgerProblems, openExport, restoreDocument, scrubExport, seal, unseal, verifyBackups, type BackupStore, type LedgerEntry } from '../../../supabase/staged-functions/_shared/careers/backup.ts';
import { defaultLimits, defaults, type Config } from '../../../supabase/staged-functions/_shared/careers/config.ts';
import { renderEmail, retryDelayMs, sendDueEmails, type EmailConfig, type Message, type SendResult } from '../../../supabase/staged-functions/_shared/careers/email.ts';
import { eraseApplication } from '../../../supabase/staged-functions/_shared/careers/erasure.ts';
import { lockedRun } from '../../../supabase/staged-functions/_shared/careers/housekeeping.ts';
import { runDue, SCHEDULE, type MaintenanceDeps } from '../../../supabase/staged-functions/_shared/careers/maintenance.ts';
import { restDb, sha256Hex, type FileStore } from '../../../supabase/staged-functions/_shared/careers/ports.ts';
import { handleScanner } from '../../../supabase/staged-functions/_shared/careers/pull.ts';
import { reconcileStorage } from '../../../supabase/staged-functions/_shared/careers/reconcile.ts';
import { addMonths, retentionRun } from '../../../supabase/staged-functions/_shared/careers/retention.ts';
import { signV4 } from '../../../supabase/staged-functions/_shared/careers/s3.ts';
import { recordChecks, releaseStoredPair } from '../../../supabase/staged-functions/_shared/careers/scanner.ts';
import { handleStaff, type Staff, type StaffAnswer, type StaffDeps } from '../../../supabase/staged-functions/_shared/careers/staff.ts';

const REST = 'http://127.0.0.1:3999', ADMIN = '11111111-1111-4111-8111-111111111111', EDITOR = '22222222-2222-4222-8222-222222222222', OUTSIDER = '33333333-3333-4333-8333-333333333333';
const Q = defaults.quarantineBucket, R = defaults.releasedBucket;
const b64 = (v: string | Buffer) => Buffer.from(v).toString('base64url');
function jwt(role: string, sub?: string): string {
  const body = `${b64(JSON.stringify({ alg: 'HS256', typ: 'JWT' }))}.${b64(JSON.stringify({ role, ...(sub ? { sub } : {}), exp: Math.floor(Date.now() / 1000) + 3600 }))}`;
  return `${body}.${b64(createHmac('sha256', process.env['JWT_SECRET'] ?? '').update(body).digest())}`;
}
const db = restDb(REST, jwt('service_role'));
function sql(q: string, role = 'postgres'): string {
  const r = Bun.spawnSync(['psql', '-h', '/tmp/careers-sql', '-p', '5499', '-U', role === 'supabase_admin' ? 'supabase_admin' : 'postgres', '-d', 'postgres', '-Atq', '-v', 'ON_ERROR_STOP=1', '-c', role === 'postgres' || role === 'supabase_admin' ? q : `set role ${role}; ${q}`]);
  if (r.exitCode !== 0) throw new Error(`sql failed: ${r.stderr.toString().slice(0, 300)}`);
  return r.stdout.toString().trim();
}
class Files implements FileStore {
  objects = new Map<string, Uint8Array>(); signed = new Set<string>(); blind = false; stuck = false;
  async signUpload(bucket: string, path: string) { this.signed.add(`${bucket}/${path}`); return { url: `mem://${bucket}/${path}`, token: 'signed' }; }
  async download(bucket: string, path: string, maxBytes: number) { const o = this.objects.get(`${bucket}/${path}`); return !o || o.length > maxBytes ? null : o; }
  async put(bucket: string, path: string, bytes: Uint8Array) { const k = `${bucket}/${path}`; if (this.objects.has(k)) throw new Error('exists'); this.objects.set(k, bytes); }
  async remove(bucket: string, paths: string[]) { if (this.stuck) return; for (const p of paths) this.objects.delete(`${bucket}/${p}`); }
  async exists(bucket: string, path: string) { if (this.blind) throw new Error('storage unavailable'); return this.objects.has(`${bucket}/${path}`); }
  async list(bucket: string, prefix: string) {
    const out = new Set<string>();
    for (const k of this.objects.keys()) { if (!k.startsWith(`${bucket}/`)) continue; const rest = k.slice(bucket.length + 1); if (prefix === '') out.add(rest.split('/')[0]!); else if (rest.startsWith(`${prefix}/`)) out.add(rest.slice(prefix.length + 1)); }
    return [...out];
  }
  upload(url: string, bytes: Uint8Array) { this.objects.set(url.replace('mem://', ''), bytes); }
}
class Vault implements BackupStore {
  objects = new Map<string, Uint8Array>(); down = false;
  private up() { if (this.down) throw new Error('backup store unavailable'); }
  async put(key: string, bytes: Uint8Array) { this.up(); this.objects.set(key, bytes); }
  async get(key: string) { this.up(); return this.objects.get(key) ?? null; }
  async remove(key: string) { this.up(); this.objects.delete(key); }
  async list(prefix: string) { this.up(); return [...this.objects.keys()].filter((k) => k.startsWith(prefix)); }
}
const pdf = (text: string) => new TextEncoder().encode(`%PDF-1.4\n1 0 obj\n<< /Type /Catalog >>\nendobj\n% ${text}\ntrailer\n<< /Root 1 0 R >>\n%%EOF\n`);
const files = new Files(), vault = new Vault();
const BACKUP_KEY = randomBytes(32).toString('base64');
let clock = 0;   // milliseconds added to the real time (mock clock)
const nowMs = () => Date.now() + clock;
const logs: Array<{ event: string; fields?: Record<string, unknown> }> = [];
const log = (event: string, fields?: Record<string, unknown>) => { logs.push({ event, fields }); };
const cfg: Config = { ...defaults, allowedOrigins: [], limits: { ...defaultLimits }, limitKey: 'local-limit-key-0123456789abcdef0123456789', maxOpenPerJob: 500, maxOpenTotal: 5000, turnstileSiteKey: 'local-site-key-000' };
for (const k of Object.keys(cfg.limits) as Array<keyof typeof cfg.limits>) cfg.limits[k] = { window: cfg.limits[k].window, max: 100000 };
const applyDeps: Deps = { db, store: files, cfg, verifyBot: async () => ({ ok: true }), log: () => {}, randomToken: () => randomBytes(32).toString('hex'), today: () => '2026-12-21' };
let ipSeq = 0;
const call = (body: unknown) => handleApply({ method: 'POST', contentType: 'application/json', body: JSON.stringify(body), ip: `203.0.113.${(ipSeq++ % 250) + 1}` }, applyDeps);
const NOTICE = () => sql(`select id from public.careers_privacy_notices where language='en' and effective_from<=now() order by effective_from desc, created_at desc, id limit 1`);
interface App { id: string; reference: string; doc: string; path: string; sha: string; candidate: string; bytes: Uint8Array }
async function apply(slug: string, over: { email?: string; pool?: boolean; text?: string } = {}): Promise<App> {
  const bytes = pdf(over.text ?? randomUUID());
  const s = await call({ action: 'start', slug, turnstile_token: 'ok' }); if (!s.body['ok']) throw new Error(`start ${JSON.stringify(s.body)}`);
  files.upload((s.body['upload'] as { url: string }).url, bytes);
  const r = await call({ action: 'finalize', attempt_id: s.body['attempt_id'], attempt_token: s.body['attempt_token'], language: 'en', notice_id: NOTICE(), recruitment_consent: true, talent_pool_consent: over.pool ?? false, cv_filename: 'Fictional CV.pdf',
    fields: { first_name: 'Fictional', last_name: 'Applicant', email: over.email ?? `p5-${randomUUID().slice(0, 8)}@example.invalid`, phone: '+52 55 0000 0000', location: 'Testville', position: 'Fictional role', linkedin_url: null, comments: 'Fictional comment' } });
  if (!r.body['ok']) throw new Error(`finalize ${JSON.stringify(r.body)}`);
  const row = sql(`select concat_ws('|', a.id, d.id, d.storage_path, d.sha256, coalesce(a.candidate_id::text,'')) from public.careers_applications a join public.careers_application_documents d on d.application_id=a.id where a.reference='${r.body['reference']}'`).split('|');
  return { id: row[0]!, reference: String(r.body['reference']), doc: row[1]!, path: row[2]!, sha: row[3]!, candidate: row[4]!, bytes };
}
const releaseDeps = { db, store: files, quarantineBucket: Q, releasedBucket: R, maxBytes: defaults.maxBytes, log, nowMs: () => Date.now() };
async function release(a: App) {
  await recordChecks(db, a.doc, a.sha, { inspection: 'passed', inspectionEngine: 'sync-pdf-policy/1.1.0 test', scan: 'clean', scanEngine: 'clamav-test/1' });
  const out = await releaseStoredPair(releaseDeps, { id: a.doc, storage_path: a.path, sha256: a.sha, size_bytes: a.bytes.length });
  if (out !== 'released') throw new Error(`release: ${out}`);
}
const sessions = new Map<string, Staff | null>([[jwt('authenticated', ADMIN), { id: ADMIN, role: 'admin' }], [jwt('authenticated', EDITOR), { id: EDITOR, role: 'editor' }], [jwt('authenticated', OUTSIDER), null]]);
const [S_ADMIN, S_EDITOR, S_OUT] = [...sessions.keys()] as [string, string, string];
const eraseDeps = { db, store: files, quarantineBucket: Q, releasedBucket: R, copies: backupCopies(vault), log, nowMs };
const staffDeps: StaffDeps = { ...eraseDeps, maxBytes: defaults.maxBytes, randomToken: () => randomBytes(32).toString('hex'),
  verifyStaff: async (t) => { if (!sessions.has(t)) return null; return sessions.get(t) ?? null; },
  asStaff: async <T,>(t: string, fn: string, args: Record<string, unknown>) => { const r = await fetch(`${REST}/rpc/${fn}`, { method: 'POST', headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${t}` }, body: JSON.stringify(args) }); if (!r.ok) throw new Error('rpc'); return (await r.json()) as T; } };
const staff = (session: string | null, body: unknown, d: StaffDeps = staffDeps) => handleStaff({ method: 'POST', authorization: session ? `Bearer ${session}` : null, body }, d);
const brief = (r: StaffAnswer) => ('file' in r ? 'file' : `${r.status} ${r.body['code'] ?? (r.body['ok'] ? 'ok' : '')}`);
const events = (app: string) => sql(`select coalesce(string_agg(event_type, ',' order by event_type),'') from public.careers_application_events where application_id='${app}' and event_type like 'cv_%'`);
const sent: Message[] = []; let provider: (m: Message) => SendResult = () => ({ ok: true, id: `msg-${sent.length}` });
const mailer = { send: async (m: Message) => { const r = provider(m); if (r.ok) sent.push(m); return r; } };
const emailCfg: EmailConfig = { from: 'SYNC TALENT Careers <notifications@example.invalid>', replyTo: 'careers@example.invalid', teamTo: 'team@example.invalid', siteUrl: 'https://example.invalid' };
const maint = (over: Partial<MaintenanceDeps> = {}): MaintenanceDeps => ({ db, store: files, quarantineBucket: Q, releasedBucket: R, maxBytes: defaults.maxBytes, backup: vault, backupKey: BACKUP_KEY, copies: backupCopies(vault), mailer, email: emailCfg, log, nowMs, ...over });
const outbox = (app: string) => sql(`select coalesce(string_agg(kind||':'||status||':'||attempts||':'||coalesce(last_error_code,'-'), ',' order by kind),'') from public.careers_email_outbox where application_id='${app}'`);
const newJob = (slug: string) => sql(`insert into public.careers_jobs(slug,title,location_display,summary,about_opportunity,mandate,responsibilities,candidate_profile,opportunity_offers,public_company_description,application_method) values('${slug}','Fictional <Role> & Co','Testville','s','a','m','r','c','o','d','native'); update public.careers_jobs set status='active' where slug='${slug}'`, 'service_role');

const results: Array<[string, boolean, string]> = [];
async function check(name: string, run: () => Promise<unknown>) { try { await run(); results.push([name, true, '']); } catch (e) { results.push([name, false, e instanceof Error ? e.message : String(e)]); } finally { clock = 0; files.blind = false; files.stuck = false; vault.down = false; provider = () => ({ ok: true, id: `msg-${sent.length}` }); } }
function eq(actual: unknown, expected: unknown, what = '') { const a = JSON.stringify(actual), e = JSON.stringify(expected); if (a !== e) throw new Error(`${what}: expected ${e}, got ${a}`); }

// Earlier fixtures leave the email queue: everything queued so far is closed, so each test sees only its own rows.
await sendDueEmails(maint({ mailer: null, email: null }));
const quiet = () => sql(`update public.careers_email_outbox set status='dead', last_error_code='fixture' where status not in ('dead','sent')`, 'service_role');
quiet();
const park = () => sql(`update public.careers_application_documents set deleted_at=now() where released_at is not null and deleted_at is null`, 'service_role');
park();   // released fixtures of the earlier test file: their files live in that file's store
newJob('fictional-p5');

await check('E01 CV download: authorized for one staff member, used once through that person\'s own session, delivered byte for byte, both steps in the history', async () => {
  const a = await apply('fictional-p5');
  eq(brief(await staff(S_EDITOR, { action: 'grant', document_id: a.doc })), '404 unavailable', 'a quarantined document cannot be authorized');
  await release(a);
  eq([brief(await staff(null, { action: 'grant', document_id: a.doc })), brief(await staff(S_OUT, { action: 'grant', document_id: a.doc })), brief(await staff('not-a-session-token-000000', { action: 'grant', document_id: a.doc }))], ['401 unauthorized', '401 unauthorized', '401 unauthorized'], 'no session, a signed-in non-member, an unknown token');
  const g = await staff(S_EDITOR, { action: 'grant', document_id: a.doc }); if ('file' in g) throw new Error('grant returned a file');
  const token = String(g.body['token']); eq([g.status, /^[0-9a-f]{64}$/.test(token), g.body['expires_in']], [200, true, 120], 'grant');
  eq(sql(`select count(*)||'|'||bool_and(token_sha256 <> '${token}') from public.careers_download_grants where document_id='${a.doc}'`), '1|true', 'only the hash of the token is stored');
  eq(brief(await staff(S_ADMIN, { action: 'download', token })), '404 unavailable', 'another staff member cannot use the grant');
  eq(brief(await staff(S_EDITOR, { action: 'download', token: 'f'.repeat(64) })), '404 unavailable', 'a wrong token');
  const d1 = await staff(S_EDITOR, { action: 'download', token }); if (!('file' in d1)) throw new Error(`download refused: ${brief(d1)}`);
  eq([await sha256Hex(d1.file), d1.filename], [a.sha, `CV-${a.reference}.pdf`], 'delivered bytes and generated name');
  eq(brief(await staff(S_EDITOR, { action: 'download', token })), '404 unavailable', 'a grant works once');
  eq(events(a.id), 'cv_download_authorized,cv_download_started', 'history');
  // Twenty simultaneous uses of one grant: exactly one delivery.
  const g2 = await staff(S_ADMIN, { action: 'grant', document_id: a.doc }); if ('file' in g2) throw new Error();
  const many = await Promise.all(Array.from({ length: 20 }, () => staff(S_ADMIN, { action: 'download', token: g2.body['token'] })));
  eq(many.filter((r) => 'file' in r).length, 1, 'simultaneous uses');
  // The stored file no longer matches its checksum: nothing is delivered.
  const g3 = await staff(S_ADMIN, { action: 'grant', document_id: a.doc }); if ('file' in g3) throw new Error();
  files.objects.set(`${R}/${a.path}`, pdf('tampered'));
  eq(brief(await staff(S_ADMIN, { action: 'download', token: g3.body['token'] })), '404 unavailable', 'changed bytes');
  files.objects.set(`${R}/${a.path}`, a.bytes);
  // A grant issued before an erasure is useless afterwards.
  const g4 = await staff(S_ADMIN, { action: 'grant', document_id: a.doc }); if ('file' in g4) throw new Error();
  eq(brief(await staff(S_ADMIN, { action: 'erase', application_id: a.id, reason: 'manual' })), '200 ok', 'erase');
  eq([brief(await staff(S_ADMIN, { action: 'download', token: g4.body['token'] })), brief(await staff(S_ADMIN, { action: 'grant', document_id: a.doc }))], ['404 unavailable', '404 unavailable'], 'after erasure');
  eq(logs.some((l) => JSON.stringify(l).includes(token)), false, 'no token in the logs');
});

await check('E02 erasure: files leave both buckets first, then the application and the person are anonymized; Admin only; safe to repeat', async () => {
  const mail = `p5-two-${randomUUID().slice(0, 6)}@example.invalid`;
  const a = await apply('fictional-p5', { email: mail, pool: true }); await release(a);
  const b = await apply('fictional-p5'); // separate person, stays in quarantine
  sql(`set request.jwt.claims='{"sub":"${ADMIN}","role":"authenticated"}'; set role authenticated; insert into public.careers_application_notes(application_id, body) values('${a.id}','Fictional note naming the person')`);
  eq(brief(await staff(S_EDITOR, { action: 'erase', application_id: a.id, reason: 'data_request' })), '403 forbidden', 'Editor');
  eq(brief(await staff(S_ADMIN, { action: 'erase', application_id: a.id, reason: 'retention' })), '400 invalid', 'staff cannot claim the automatic reason');
  eq(brief(await staff(S_ADMIN, { action: 'erase', application_id: randomUUID(), reason: 'manual' })), '404 unavailable', 'unknown application');
  const r = await staff(S_ADMIN, { action: 'erase', application_id: a.id, reason: 'data_request' }); if ('file' in r) throw new Error();
  eq([r.body['ok'], r.body['application'], r.body['candidate'], r.body['documents']], [true, 'anonymized', 'anonymized', 1], 'result');
  eq([files.objects.has(`${Q}/${a.path}`), files.objects.has(`${R}/${a.path}`)], [false, false], 'files');
  eq(sql(`select concat_ws('|', (a.anonymized_at is not null), a.submitted_email is null, a.comments is null, a.candidate_id is null, d.original_filename, (d.deleted_at is not null),
     (select body from public.careers_application_notes n where n.application_id=a.id), (select concat_ws(',', anonymized_at is not null, email is null, talent_pool) from public.careers_candidates c where c.id='${a.candidate}'),
     (select string_agg(scope||':'||reason||':'||coalesce(erased_by::text,'-'), ',' order by scope) from public.careers_erasure_log e where e.application_id=a.id or e.candidate_id='${a.candidate}'))
     from public.careers_applications a join public.careers_application_documents d on d.application_id=a.id where a.id='${a.id}'`),
    `t|t|t|t|[redacted]|t|[redacted]|t,t,f|anonymized:data_request:${ADMIN},full:data_request:${ADMIN}`, 'records');
  eq(outbox(a.id), 'candidate_confirmation:dead:0:erased,team_notification:dead:0:erased', 'queued emails stopped');
  const again = await staff(S_ADMIN, { action: 'erase', application_id: a.id, reason: 'data_request' }); if ('file' in again) throw new Error();
  eq([again.body['application'], again.body['candidate'], sql(`select count(*) from public.careers_erasure_log where application_id='${a.id}' or candidate_id='${a.candidate}'`)], ['already', 'already', '2'], 'repeat');
  eq(sql(`select (anonymized_at is null)||'|'||(select count(*) from public.careers_application_documents where application_id='${b.id}' and deleted_at is null) from public.careers_applications where id='${b.id}'`), 'true|1', 'another application is untouched');
  // A quarantined, never released file is erased the same way.
  const rb = await eraseApplication(eraseDeps, b.id, 'manual', ADMIN);
  eq([rb.ok && rb.application, files.objects.has(`${Q}/${b.path}`)], ['anonymized', false], 'quarantined file');
});

await check('E03 erasure fails closed: if storage cannot confirm that the files are gone, nothing is anonymized; the next attempt completes', async () => {
  const a = await apply('fictional-p5'); await release(a);
  files.blind = true; files.stuck = true; let threw = false; try { await eraseApplication(eraseDeps, a.id, 'manual', ADMIN); } catch { threw = true; }
  eq([threw, sql(`select (anonymized_at is null) from public.careers_applications where id='${a.id}'`)], [true, 't'], 'storage cannot answer');
  files.blind = false; files.stuck = true;
  eq(await eraseApplication(eraseDeps, a.id, 'manual', ADMIN), { ok: false, code: 'files_remaining' }, 'a file is still there');
  eq(sql(`select concat_ws('|', (a.anonymized_at is null), (d.deleted_at is not null), (select count(*) from public.careers_erasure_log e where e.application_id=a.id)) from public.careers_applications a join public.careers_application_documents d on d.application_id=a.id where a.id='${a.id}'`), 't|t|0', 'marked deleted (download blocked), not anonymized, no ledger entry');
  const g = await staff(S_ADMIN, { action: 'grant', document_id: a.doc }); eq(brief(g), '404 unavailable', 'no download of a file being erased');
  files.stuck = false; const r = await eraseApplication(eraseDeps, a.id, 'manual', ADMIN);
  eq([r.ok && r.application, files.objects.has(`${R}/${a.path}`)], ['anonymized', false], 'completed');
  // The person is kept while another of their applications remains, and erased with the last one.
  const mail = `p5-same-${randomUUID().slice(0, 6)}@example.invalid`; const one = await apply('fictional-p5', { email: mail });
  const two = await apply('fictional-p5', { email: mail });   // same email: a suggestion, never linked automatically
  eq(sql(`select match_status||'|'||(candidate_id is null) from public.careers_applications where id='${two.id}'`), 'suggested|true', 'second application');
  const r1 = await eraseApplication(eraseDeps, one.id, 'manual', ADMIN); eq(r1.ok && r1.candidate, 'anonymized', 'the only linked application: the person goes too');
  eq(sql(`select match_status||'|'||(matched_candidate_id is null) from public.careers_applications where id='${two.id}'`), 'rejected|true', 'the suggestion pointing to the erased person lapses');
});

await check('E04 email: queued once per application and kind, sent once, retried with growing pauses, given up after bounded attempts; never blocks an application', async () => {
  quiet(); sent.length = 0; const a = await apply('fictional-p5', { email: 'fictional.reader@example.invalid' });
  eq(outbox(a.id), 'candidate_confirmation:pending:0:-,team_notification:pending:0:-', 'queued by the submission');
  const off = await sendDueEmails(maint({ mailer: null, email: null })); eq([off['configured'], sent.length, outbox(a.id).includes('pending')], [false, 0, true], 'not configured: nothing sent, nothing lost');
  const r1 = await sendDueEmails(maint()); eq([r1.processed, r1.failed, sent.length], [2, 0, 2], 'first run');
  const c = sent.find((m) => m.to === 'fictional.reader@example.invalid')!, t = sent.find((m) => m.to === 'team@example.invalid')!;
  eq([c.subject, c.replyTo, c.from, c.text.includes(a.reference), /malware|virus|safe|clean/i.test(c.text), c.html.includes('<Role>'), c.html.includes('&#60;Role&#62;')], ['We received your application: Fictional <Role> & Co', 'careers@example.invalid', emailCfg.from, true, false, false, true], 'candidate email');
  eq([t.text.includes('Fictional Applicant'), t.text.includes('example.invalid/admin/applications/' + a.id), /fictional\.reader|\+52/.test(t.text + t.html), new Set(sent.map((m) => m.idempotencyKey)).size], [false, true, false, 2], 'team email carries no candidate details');
  const r2 = await sendDueEmails(maint()); eq([r2.processed, sent.length, outbox(a.id)], [0, 2, 'candidate_confirmation:sent:1:-,team_notification:sent:1:-'], 'nothing is sent twice');
  eq(sql(`select count(*) from public.careers_email_outbox where application_id='${a.id}'`), '2', 'rows'); let dup = false; try { await db.insert('careers_email_outbox', { application_id: a.id, kind: 'team_notification' }); } catch { dup = true; } eq(dup, true, 'the database refuses a second row');
  // Temporary failure: retried later, not before.
  const b = await apply('fictional-p5'); provider = () => ({ ok: false, code: 'provider_503', retryable: true });
  const f1 = await sendDueEmails(maint()); eq([f1.failed, outbox(b.id)], [2, 'candidate_confirmation:failed:1:provider_503,team_notification:failed:1:provider_503'], 'failed');
  eq(sql(`select (a.anonymized_at is null)||'|'||a.status from public.careers_applications a where id='${b.id}'`), 'true|new', 'the application is unaffected');
  provider = () => ({ ok: true, id: 'late' }); const early = await sendDueEmails(maint()); eq(early.processed, 0, 'not retried before the pause is over');
  clock = retryDelayMs(1) + 1000; const late = await sendDueEmails(maint()); eq([late.processed, outbox(b.id)], [2, 'candidate_confirmation:sent:2:-,team_notification:sent:2:-'], 'retried after 15 minutes');
  eq([retryDelayMs(1), retryDelayMs(2), retryDelayMs(8)].map((m) => m / 60000), [15, 30, 720], 'pauses');
  // Permanent refusal: given up at once. A sender that died mid-send: its claim lapses and the row is sent.
  clock = 0; const p = await apply('fictional-p5'); provider = (m) => (m.to === 'team@example.invalid' ? { ok: true, id: 'x' } : { ok: false, code: 'provider_422', retryable: false });
  await sendDueEmails(maint()); eq(outbox(p.id), 'candidate_confirmation:dead:1:provider_422,team_notification:sent:1:-', 'refused address');
  const s = await apply('fictional-p5'); sql(`update public.careers_email_outbox set status='sending', attempts=1, locked_until=now()-interval '1 minute' where application_id='${s.id}'`, 'service_role');
  provider = () => ({ ok: true, id: 'y' }); await sendDueEmails(maint()); eq(outbox(s.id), 'candidate_confirmation:sent:2:-,team_notification:sent:2:-', 'abandoned claim');
  // Too old, or erased before sending: never sent.
  const o = await apply('fictional-p5'); const before = sent.length; clock = 3 * 86400_000 + 60_000; await sendDueEmails(maint());
  eq([outbox(o.id), sent.length], ['candidate_confirmation:dead:0:stale,team_notification:dead:0:stale', before], 'older than three days');
  eq(renderEmail('candidate_confirmation', 'es', { firstName: 'Ana', title: 'Gerente', reference: 'APP-2026-0000000000', applicationId: a.id }, emailCfg).subject, 'Recibimos tu postulación: Gerente', 'Spanish');
  eq(renderEmail('candidate_confirmation', 'en', { firstName: 'A', title: 'T\r\nBcc: x@y.z', reference: 'R', applicationId: a.id }, emailCfg).subject.includes('\n'), false, 'no line break in a subject');
});

await check('E05 retention: date from the vacancy closure and the consent, erased when due, never for Hired or Legal hold; talent-pool flag follows the consent records', async () => {
  newJob('fictional-retention');
  const plain = await apply('fictional-retention'), pool = await apply('fictional-retention', { pool: true }), hired = await apply('fictional-retention'), hold = await apply('fictional-retention'), wd = await apply('fictional-retention', { pool: true });
  const until = (id: string) => sql(`select coalesce(to_char(retention_until at time zone 'utc','YYYY-MM-DD'),'-') from public.careers_applications where id='${id}'`);
  await retentionRun(maint()); eq([until(plain.id), until(pool.id)], ['-', '-'], 'an open vacancy gives no date');
  sql(`update public.careers_applications set status='hired' where id='${hired.id}'; update public.careers_candidates set retention_class='legal_hold' where id='${hold.candidate}'`, 'service_role');
  // The Admin records the withdrawal through their own session (database policy); the flag still says "talent pool".
  sql(`set request.jwt.claims='{"sub":"${ADMIN}","role":"authenticated"}'; set role authenticated; insert into public.careers_consents(application_id,candidate_id,purpose,action,notice_id,language,provenance) values('${wd.id}','${wd.candidate}','talent_pool','withdrawn','${NOTICE()}','en','staff_recorded')`);
  eq(sql(`select talent_pool from public.careers_candidates where id='${wd.candidate}'`), 't', 'before the run');
  sql(`update public.careers_jobs set status='closed' where slug='fictional-retention'`, 'service_role');
  const closed = sql(`select created_at from public.careers_job_events where job_id=(select id from public.careers_jobs where slug='fictional-retention') and new_status='closed'`);
  const granted = sql(`select recorded_at from public.careers_consents where application_id='${pool.id}' and purpose='talent_pool'`);
  const r = await retentionRun(maint()); eq([r.processed, r.failed], [0, 0], 'nothing is due yet');
  eq([until(plain.id), until(pool.id), until(wd.id)], [addMonths(new Date(closed).toISOString(), 12).slice(0, 10), addMonths(new Date(granted).toISOString(), 24).slice(0, 10), addMonths(new Date(closed).toISOString(), 12).slice(0, 10)], '12 months after closure; 24 months after a standing consent; a withdrawn consent does not extend');
  eq(sql(`select talent_pool from public.careers_candidates where id='${wd.candidate}'`), 'f', 'flag follows the withdrawal');
  eq(sql(`select talent_pool from public.careers_candidates where id='${pool.candidate}'`), 't', 'a standing consent keeps the flag');
  clock = 13 * 31 * 86400_000; const due = await retentionRun(maint());
  eq([due.processed, due.held, due.failed], [2, 2, 0], 'after 13 months: two erased, Hired and Legal hold held');
  eq(sql(`select string_agg((anonymized_at is not null)::text, ',' order by x.o) from (values ('${plain.id}',1),('${wd.id}',2),('${pool.id}',3),('${hired.id}',4),('${hold.id}',5)) x(i,o) join public.careers_applications a on a.id=x.i::uuid`), 'true,true,false,false,false', 'who was erased');
  eq(sql(`select string_agg(reason||':'||coalesce(erased_by::text,'system'), ',' order by scope) from public.careers_erasure_log where application_id='${plain.id}' or candidate_id='${plain.candidate}'`), 'retention:system,retention:system', 'ledger');
  eq(files.objects.has(`${Q}/${plain.path}`), false, 'file removed');
  clock = 25 * 31 * 86400_000; const later = await retentionRun(maint()); eq([later.processed, sql(`select (anonymized_at is not null) from public.careers_applications where id='${pool.id}'`)], [1, 't'], 'after 25 months the talent-pool application goes too');
  // A reopened vacancy removes the date again.
  clock = 0; const ro = await apply('fictional-p5'); sql(`update public.careers_applications set retention_until=now()+interval '1 day' where id='${ro.id}'`, 'service_role'); await retentionRun(maint()); eq(until(ro.id), '-', 'open vacancy');
  eq(addMonths('2026-01-31T10:00:00.000Z', 1), '2026-02-28T10:00:00.000Z', 'month ends');
});

await check('E06 storage reconciliation: unaccounted objects are removed, uploads in progress and releases in progress are kept, a missing file is reported', async () => {
  const kept = await apply('fictional-p5'), rel = await apply('fictional-p5'); await release(rel);
  const lost = await apply('fictional-p5'); files.objects.delete(`${Q}/${lost.path}`);
  const s = await call({ action: 'start', slug: 'fictional-p5', turnstile_token: 'ok' }); const inProgress = (s.body['upload'] as { url: string }).url.replace('mem://', ''); files.objects.set(inProgress, pdf('uploading'));
  const orphan = `${randomUUID()}/${randomUUID()}`; files.objects.set(`${Q}/${orphan}`, pdf('orphan')); files.objects.set(`${R}/${orphan}`, pdf('orphan')); files.objects.set(`${Q}/odd/name.txt`, pdf('odd'));
  files.objects.set(`${Q}/${rel.path}`, rel.bytes);              // left behind by a release
  files.objects.set(`${R}/${kept.path}`, kept.bytes);            // a copy of a document that is not released
  const busy = await apply('fictional-p5'); files.objects.set(`${R}/${busy.path}`, busy.bytes); sql(`update public.careers_application_documents set scan_locked_until=now()+interval '2 minutes' where id='${busy.doc}'`, 'service_role');
  logs.length = 0; const r = await reconcileStorage({ db, store: files, quarantineBucket: Q, releasedBucket: R, log, nowMs });
  const has = (k: string) => files.objects.has(k);
  eq([has(`${Q}/${kept.path}`), has(`${R}/${rel.path}`), has(inProgress), has(`${R}/${busy.path}`)], [true, true, true, true], 'kept');
  eq([has(`${Q}/${orphan}`), has(`${R}/${orphan}`), has(`${Q}/odd/name.txt`), has(`${Q}/${rel.path}`), has(`${R}/${kept.path}`)], [false, false, false, false, false], 'removed');
  eq([r.complete, r.failed, logs.filter((l) => l.event === 'document_file_missing').some((l) => l.fields?.['document'] === lost.doc)], [true, 0, true], 'missing file reported');
  eq(JSON.stringify(logs).includes(orphan), false, 'no storage location in the logs');
});

await check('E07 backup: encrypted copy per released CV, verified; erasure removes it; a restore never brings back an erased document; damage is detected and repaired', async () => {
  park(); vault.objects.clear(); const a = await apply('fictional-p5', { text: 'BACKUP-MARKER-TEXT' }), q = await apply('fictional-p5'); await release(a);
  eq((await backupDue(maint({ backup: null })))['configured'], false, 'not configured: nothing happens');
  const r = await backupDue(maint()); eq([r.processed, r.failed], [1, 0], 'run');
  const copy = vault.objects.get(copyKey(a.doc))!;
  eq([Buffer.from(copy).includes('BACKUP-MARKER-TEXT'), Buffer.from(copy).includes('%PDF'), copy.length > a.bytes.length, vault.objects.has(copyKey(q.doc))], [false, false, true, false], 'the copy is encrypted; a quarantined CV is never copied');
  eq([await sha256Hex((await unseal(BACKUP_KEY, a.doc, copy))!), await unseal(BACKUP_KEY, q.doc, copy), await unseal(randomBytes(32).toString('base64'), a.doc, copy)], [a.sha, null, null], 'opens only with the key and only as this document');
  eq(sql(`select (backed_up_at is not null)||'|'||(backup_verified_at is not null) from public.careers_application_documents where id='${a.doc}'`), 'true|true', 'markers');
  const inv = [...vault.objects.keys()].filter((k) => k.startsWith('inventory/')); eq(inv.length, 1, 'inventory');
  const listing = JSON.parse(new TextDecoder().decode((await unseal(BACKUP_KEY, inv[0]!, vault.objects.get(inv[0]!)!))!)); eq([listing.documents.some((d: { id: string }) => d.id === a.doc), Array.isArray(listing.erasures), /example\.invalid|Fictional/.test(JSON.stringify(listing))], [true, true, false], 'inventory holds identifiers only');
  eq((await backupDue(maint())).processed, 0, 'a second run copies nothing');
  // Recovery of a lost file.
  eq(await restoreDocument(maint(), a.doc), 'present', 'nothing to restore'); files.objects.delete(`${R}/${a.path}`);
  eq([await restoreDocument(maint(), a.doc), await sha256Hex(files.objects.get(`${R}/${a.path}`)!)], ['restored', a.sha], 'restored byte for byte');
  eq(await restoreDocument(maint(), q.doc), 'refused', 'no copy, not released');
  // Weekly check: a damaged copy is found, discarded and made again.
  const bad = new Uint8Array(copy); bad[40] = bad[40]! ^ 1; vault.objects.set(copyKey(a.doc), bad); vault.objects.set('cv/' + randomUUID(), bad); vault.objects.set('cv/not-a-document', bad);
  const v = await verifyBackups(maint()); eq([v.failed, v.removed, vault.objects.has(copyKey(a.doc)), sql(`select backed_up_at is null from public.careers_application_documents where id='${a.doc}'`)], [1, 2, false, 't'], 'damage detected; unknown copies removed');
  eq([(await backupDue(maint())).processed, (await verifyBackups(maint())).failed], [1, 0], 'copied again and verified');
  // Erasure while the backup store is unreachable: the copy stays marked and is removed by the next backup run.
  vault.down = true; const e = await eraseApplication({ ...eraseDeps }, a.id, 'manual', ADMIN); eq([e.ok && e.application, e.ok && e.backup_pending], ['anonymized', 1], 'erased, backup removal pending');
  let threw = false; try { await restoreDocument(maint(), a.doc); } catch { threw = true; } vault.down = false;
  eq([await restoreDocument(maint(), a.doc), files.objects.has(`${R}/${a.path}`)], ['refused', false], 'a restore refuses the erased document');
  const after = await backupDue(maint()); eq([after['removed'], vault.objects.has(copyKey(a.doc)), sql(`select backup_removed_at is not null from public.careers_application_documents where id='${a.doc}'`)], [1, false, 't'], 'copy removed');
  // With the store reachable, erasure removes the copy at once. Old inventories are pruned.
  const b = await apply('fictional-p5'); await release(b); await backupDue(maint()); const eb = await eraseApplication(eraseDeps, b.id, 'manual', ADMIN);
  eq([eb.ok && eb.backup_pending, vault.objects.has(copyKey(b.doc))], [0, false], 'removed with the erasure');
  vault.objects.set('inventory/2020-01-01', bad); clock = 86400_000; await backupDue(maint()); eq(vault.objects.has('inventory/2020-01-01'), false, 'inventories older than 35 days removed');
  void threw;
});

await check('E08 schedule: each process runs when due and not again; the trigger carries no parameter and needs the verified worker identity; a run that lost its lock is not recorded as succeeded', async () => {
  sql(`delete from public.careers_job_runs`, 'service_role');
  const first = await runDue(maint()); eq(Object.keys(first).sort(), SCHEDULE.map((s) => s.job).sort(), 'everything was due');
  eq(Object.values(first).every((r) => typeof r === 'object' && r !== null && (r as { ran: boolean }).ran === true), true, 'all ran');
  eq(sql(`select string_agg(job||':'||status, ',' order by job) from public.careers_job_runs`), 'backup_verify:succeeded,cv_backup:succeeded,email_retry:succeeded,limits_purge:succeeded,retention_check:succeeded,upload_cleanup:succeeded', 'run register');
  eq(await runDue(maint()), {}, 'nothing is due immediately afterwards');
  clock = 15 * 60_000; eq(Object.keys(await runDue(maint())), ['email_retry'], 'after 15 minutes: email only');
  clock = 61 * 60_000; eq(Object.keys(await runDue(maint())).sort(), ['email_retry', 'upload_cleanup'], 'after an hour');
  clock = 0; const tight = await runDue(maint({ nowMs: () => Date.now() + 24 * 3600_000, startedMs: Date.now() + 24 * 3600_000 - 100_000 })); eq(Object.values(tight).every((v) => v === 'deferred'), true, 'no process is started without time to finish');
  // The endpoint.
  const verify = async (t: unknown) => { if (t !== 'aaa.bbb.ccc') throw Object.assign(new Error('x'), { code: 'signature' }); return { sub: '123456789012345678901', email: 'w@p.iam.gserviceaccount.com' }; };
  let ran = 0; const scannerDeps = { db, store: Object.assign(files, { signDownload: async () => 'x' }), ticketSecret: 'k'.repeat(40), quarantineBucket: Q, releasedBucket: R, maxBytes: defaults.maxBytes, log, uuid: () => randomUUID(), nowMs, verify, maintain: async () => { ran += 1; return { email_retry: { ran: true } }; } };
  const hit = (identity: string | null, body: unknown) => handleScanner({ method: 'POST', identity, body: async () => body }, scannerDeps as never);
  eq([(await hit(null, { action: 'maintain' })).status, (await hit('xxx.yyy.zzz', { action: 'maintain' })).status, ran], [404, 404, 0], 'without the identity: like a missing function');
  const ok = await hit('aaa.bbb.ccc', { action: 'maintain', task: 'retention_check', document_id: 'x' }); eq([ok.status, ok.body['ok'], ran], [200, true, 1], 'with the identity');
  // Lock ownership.
  const r = await lockedRun({ db, log, nowMs: () => Date.now() }, 'limits_purge', 20, async () => { sql(`update public.careers_job_runs set lock_expires_at=now()-interval '1 second' where job='limits_purge' and finished_at is null`, 'service_role'); return { processed: 5, failed: 0 }; });
  eq([r.ran, sql(`select status||':'||coalesce(error_code,'-') from public.careers_job_runs where job='limits_purge' order by started_at desc limit 1`)], [true, 'failed:lock_lost'], 'lost lock');
});

await check('E09 backup store requests are signed as the S3 interface requires (published AWS example)', async () => {
  const h = await signV4({ method: 'GET', host: 'examplebucket.s3.amazonaws.com', path: '/test.txt', headers: { range: 'bytes=0-9' }, payloadHash: 'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855',
    amzDate: '20130524T000000Z', region: 'us-east-1', service: 's3', accessKeyId: 'AKIAIOSFODNN7EXAMPLE', secretAccessKey: 'wJalrXUtnFEMI/K7MDENG/bPxRfiCYEXAMPLEKEY' });
  eq(h['authorization'], 'AWS4-HMAC-SHA256 Credential=AKIAIOSFODNN7EXAMPLE/20130524/us-east-1/s3/aws4_request, SignedHeaders=host;range;x-amz-content-sha256;x-amz-date, Signature=f0e8bdb87c964420e857bd35b5d6ed310bd44f0170aba48dd91039c6036bdb41', 'signature');
});

await check('E10 form context: the site key comes from the server; without one no form is offered', async () => {
  const c = await call({ action: 'context', slug: 'fictional-p5', language: 'en' }); eq([c.body['accepting'], c.body['turnstile_site_key']], [true, 'local-site-key-000'], 'configured');
  const none = await handleApply({ method: 'POST', contentType: 'application/json', body: JSON.stringify({ action: 'context', slug: 'fictional-p5', language: 'en' }), ip: '203.0.113.9' }, { ...applyDeps, cfg: { ...cfg, turnstileSiteKey: '' } });
  eq([none.body['accepting'], none.body['reason']], [false, 'disabled'], 'not configured');
});

await check('E11 acceptance-test vacancy: never public; closed for everyone except a signed-in Admin, on every step; the fictional notice is never valid for a real vacancy', async () => {
  newJob('acceptance-test-p5');
  eq(sql(`select status||'|'||(select count(*) from public.careers_public_positions where slug like 'acceptance-test-%')||'|'||(select jsonb_array_length(public.careers_public_jobs('acceptance-test-p5',0,10)))||'|'||(select count(*) from jsonb_array_elements(public.careers_public_jobs(null,0,100)) e where e->>'slug' like 'acceptance-test-%') from public.careers_jobs where slug='acceptance-test-p5'`), 'active|0|0|0', 'not public');
  const admin: Deps = { ...applyDeps, verifyAdminSession: async (s) => s === S_ADMIN };
  const go = (body: Record<string, unknown>, d: Deps = admin) => handleApply({ method: 'POST', contentType: 'application/json', body: JSON.stringify(body), ip: `203.0.113.${(ipSeq++ % 250) + 1}` }, d);
  const ctx = { action: 'context', slug: 'acceptance-test-p5', language: 'en' }, start = { action: 'start', slug: 'acceptance-test-p5', turnstile_token: 'ok' };
  const closed = (r: { body: Record<string, unknown> }) => `${r.body['accepting'] ?? r.body['ok']}|${r.body['reason'] ?? r.body['code']}`;
  // context: visitor, Editor session, forged value, endpoint without the check, check unavailable -> the answer of a vacancy that does not exist
  const unknown = closed(await go({ ...ctx, slug: 'no-such-vacancy' }));
  eq([closed(await go(ctx)), closed(await go({ ...ctx, acceptance_session: S_EDITOR })), closed(await go({ ...ctx, acceptance_session: 'x' })), closed(await go({ ...ctx, acceptance_session: S_ADMIN }, applyDeps)),
    closed(await go({ ...ctx, acceptance_session: S_ADMIN }, { ...applyDeps, verifyAdminSession: async () => { throw new Error('down'); } }))], Array(5).fill(unknown), 'context refusals');
  eq(unknown, 'false|closed', 'unknown vacancy');
  eq((await go({ ...ctx, acceptance_session: S_ADMIN })).body['accepting'], true, 'Admin context');
  // start: no upload address without the Admin session, and the bot check still applies with it
  const before = sql(`select count(*) from public.careers_upload_intents`);
  eq([closed(await go(start)), closed(await go({ ...start, acceptance_session: S_EDITOR })), closed(await go({ ...start, acceptance_session: S_OUT }))], Array(3).fill('false|closed'), 'start refusals');
  eq(closed(await go({ ...start, acceptance_session: S_ADMIN }, { ...admin, verifyBot: async () => ({ ok: false, reason: 'failed' as const }) })), 'false|bot_check_failed', 'bot check still required');
  eq(sql(`select count(*) from public.careers_upload_intents`), before, 'no attempt opened');
  const s = await go({ ...start, acceptance_session: S_ADMIN }); eq(s.body['ok'], true, 'Admin start');
  files.upload((s.body['upload'] as { url: string }).url, pdf('acceptance'));
  const fin = { action: 'finalize', attempt_id: s.body['attempt_id'], attempt_token: s.body['attempt_token'], language: 'en', notice_id: NOTICE(), recruitment_consent: true, talent_pool_consent: false, cv_filename: 'cv.pdf',
    fields: { first_name: 'Fictional', last_name: 'Acceptance', email: 'acceptance@example.invalid', phone: '+52 55 0000 0000', location: 'Testville', position: 'Role', linkedin_url: null, comments: null } };
  // finalize: the attempt token alone is not enough
  eq([closed(await go(fin)), closed(await go({ ...fin, acceptance_session: S_EDITOR }))], ['false|closed', 'false|closed'], 'finalize refusals');
  eq(sql(`select count(*) from public.careers_applications a join public.careers_jobs j on j.id=a.job_id where j.slug='acceptance-test-p5'`), '0', 'nothing stored');
  const done = await go({ ...fin, acceptance_session: S_ADMIN }); eq(done.body['ok'], true, 'Admin finalize');
  eq(sql(`select count(*) from public.careers_public_positions where slug like 'acceptance-test-%'`), '0', 'still not public');
  // The fictional notice: in force (dated far in the past is not enough here, so it is made the newest) -> real vacancies are closed, the acceptance vacancy is not.
  sql(`insert into public.careers_privacy_notices(version, language, effective_from, content_sha256, public_url) values ('ACCEPTANCE-TEST-1','en',now(),repeat('c',64),'https://example.invalid/privacy')`);
  const real = await call({ action: 'context', slug: 'fictional-p5', language: 'en' }); eq([real.body['accepting'], real.body['reason']], [false, 'notice_unavailable'], 'real vacancy under the fictional notice');
  const rs = await call({ action: 'start', slug: 'fictional-p5', turnstile_token: 'ok' }); files.upload((rs.body['upload'] as { url: string }).url, pdf('real'));
  const rf = await call({ ...fin, attempt_id: rs.body['attempt_id'], attempt_token: rs.body['attempt_token'], notice_id: NOTICE() }); eq(closed(rf), 'false|notice_unavailable', 'real application under the fictional notice');
  eq((await go({ ...ctx, acceptance_session: S_ADMIN })).body['accepting'], true, 'acceptance vacancy under the fictional notice');
  // A real notice with a later date takes over again.
  sql(`insert into public.careers_privacy_notices(version, language, effective_from, content_sha256, public_url) values ('TEST-AFTER','en',now(),repeat('d',64),'https://example.invalid/privacy')`);
  eq((await call({ action: 'context', slug: 'fictional-p5', language: 'en' })).body['accepting'], true, 'real notice in force again');
});

await check('E12 database export: complete, encrypted, verified; older exports expire; consistency and erasure-ledger checks; a restore applies the current ledger so that nobody erased since returns', async () => {
  park(); vault.objects.clear(); sql(`delete from public.careers_job_runs`, 'service_role');
  const keep = await apply('fictional-p5', { email: 'export.keep@example.invalid' }), gone = await apply('fictional-p5', { email: 'export.gone@example.invalid', text: 'EXPORT-MARKER' });
  await release(keep); await release(gone);
  vault.objects.set('db/2020-01-01', new Uint8Array([1])); vault.objects.set('db/not-a-date', new Uint8Array([1]));
  const r = await backupDue(maint()); eq([r.failed, Number(r['exported']) > 10], [0, true], 'daily run');
  const day = new Date(nowMs()).toISOString().slice(0, 10), name = exportName(day), sealed = vault.objects.get(name)!;
  eq([vault.objects.has('db/2020-01-01'), vault.objects.has('db/not-a-date'), !!sealed], [false, true, true], 'old export removed, unrelated object untouched');
  const text = Buffer.from(sealed).toString('latin1');
  eq([text.includes('export.gone'), text.includes('careers_applications'), text.includes(gone.id)], [false, false, false], 'nothing readable in the stored export');
  eq([await openExport(randomBytes(32).toString('base64'), name, sealed), await openExport(BACKUP_KEY, 'db/2027-01-01', sealed)], [null, null], 'wrong key, or passed off under another date');
  const opened = await openExport(BACKUP_KEY, name, sealed); if (!opened) throw new Error('export does not open');
  const exp = opened.export;
  eq(Object.keys(exp.tables).length, 15, 'tables');
  for (const [table, rows] of Object.entries(exp.tables)) eq(rows.length, Number(sql(`select count(*) from public.${table}`)), `rows of ${table}`);
  eq([exportProblems(exp), exp.tables['careers_applications']!.some((a) => a['submitted_email'] === 'export.gone@example.invalid')], [[], true], 'consistent, and it holds the person');
  // Detection: a damaged export, a missing table, a broken link.
  const broken = JSON.parse(JSON.stringify(exp)); broken.tables['careers_application_documents'][0]['application_id'] = randomUUID(); delete broken.tables['careers_consents'];
  eq(exportProblems(broken), ['missing:careers_consents'], 'missing table');
  broken.tables['careers_consents'] = []; broken.counts['careers_consents'] = 0;
  eq(exportProblems(broken).some((p) => p.startsWith('orphan:careers_application_documents.application_id')), true, 'broken link');
  // The person is erased AFTER the export was taken.
  eq((await eraseApplication(eraseDeps, gone.id, 'data_request', ADMIN)).ok, true, 'erase');
  const ledger = await db.select<LedgerEntry>('careers_erasure_log', 'select=application_id,candidate_id,scope,reason,erased_at&order=erased_at.asc');
  const scrubbed = scrubExport(exp, ledger), row = scrubbed.export.tables['careers_applications']!.find((a) => a['id'] === gone.id)!;
  eq([scrubbed.applications >= 1, row['submitted_email'], row['submitted_first_name'], row['comments'], row['anonymized_at'] !== null, JSON.stringify(scrubbed.export).includes('export.gone'), exportProblems(scrubbed.export)], [true, null, null, null, true, false, []], 'erased person is not in the scrubbed export');
  eq(scrubbed.export.tables['careers_application_documents']!.filter((d) => d['application_id'] === gone.id).every((d) => d['deleted_at'] && d['original_filename'] === '[redacted]'), true, 'documents of the erased application');
  eq(scrubbed.export.tables['careers_applications']!.find((a) => a['id'] === keep.id)!['submitted_email'], 'export.keep@example.invalid', 'everybody else is unchanged');
  eq(scrubbed.export.tables['careers_erasure_log']!.length >= ledger.length, true, 'the ledger is carried forward');
  eq(JSON.stringify(scrubExport(scrubbed.export, ledger).export), JSON.stringify(scrubbed.export), 'applying the ledger twice changes nothing');
  // The same through the offline tool, as an operator would run it (key from the environment only).
  const dir = `/tmp/p5-recovery-${randomUUID()}`; await Bun.$`mkdir -p ${dir}`.quiet(); await Bun.write(`${dir}/sealed`, sealed); await Bun.write(`${dir}/ledger.json`, JSON.stringify({ erasures: ledger }));
  const tool = (...args: string[]) => Bun.spawnSync(['bun', 'scripts/careers/backup-tool.ts', ...args], { env: { ...process.env, CAREERS_BACKUP_KEY: BACKUP_KEY } });
  eq([tool('open', `${dir}/sealed`, name, `${dir}/export.json`).exitCode, tool('check', `${dir}/export.json`).exitCode, tool('scrub', `${dir}/export.json`, `${dir}/ledger.json`, `${dir}/clean.json`).exitCode], [0, 0, 0], 'tool');
  eq([(await Bun.file(`${dir}/clean.json`).text()).includes('export.gone'), (await Bun.file(`${dir}/export.json`).text()).includes('export.gone')], [false, true], 'tool output');
  eq(Bun.spawnSync(['bun', 'scripts/careers/backup-tool.ts', 'open', `${dir}/sealed`, name, `${dir}/x.json`], { env: { ...process.env, CAREERS_BACKUP_KEY: randomBytes(32).toString('base64') } }).exitCode, 1, 'tool with a wrong key');
  await Bun.$`rm -rf ${dir}`.quiet();
  // Weekly verification: newest export opens and is consistent; the ledger matches the live records.
  eq(await ledgerProblems({ db }), [], 'ledger consistent');
  const v = await verifyBackups(maint()); eq([v.failed, v['export_verified']], [0, day], 'weekly verification');
  vault.objects.set(name, sealed.slice(0, sealed.length - 9)); eq((await verifyBackups(maint())).failed, 1, 'damaged export detected');
  vault.objects.delete(name); eq((await verifyBackups(maint())).failed, 1, 'missing export detected');
  // A store that refuses the export: the run reports a failure and the CV copies are unaffected.
  const refusing: BackupStore = { ...vault, put: async (k, b) => { if (k.startsWith('db/')) throw new Error('refused'); vault.objects.set(k, b); }, get: (k) => vault.get(k), remove: (k) => vault.remove(k), list: (p) => vault.list(p) };
  const f = await backupDue(maint({ backup: refusing, copies: backupCopies(refusing) })); eq([f.failed, vault.objects.has(copyKey(keep.doc))], [1, true], 'export refused');
});

const failed = results.filter((r) => !r[1]);
for (const [name, ok, detail] of results) console.log(`${ok ? 'PASS' : 'FAIL'}  ${name}${ok ? '' : `\n      ${detail}`}`);
console.log(`\n${results.length - failed.length} of ${results.length} passed`);
process.exit(failed.length ? 1 : 0);
