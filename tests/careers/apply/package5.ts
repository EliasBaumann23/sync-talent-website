// Package 5, isolated. REAL: the local database (all installed migrations plus Migration D, real roles, row security,
// triggers) and the staged backend logic. MOCK: file store, backup store, mail provider, bot check, clock where stated.
// FICTIONAL data only. Run by run.sh after integration.ts, against the same local database.
import { createHmac, randomBytes, randomUUID } from 'node:crypto';
import { handleApply, type Deps } from '../../../supabase/staged-functions/_shared/careers/apply.ts';
import { erasureRecordStatus, reconcileErasureRecords, backupCopies, backupDue, backupKeyBytes, backupSetup, copyKey, erasureRecords, exportName, exportProblems, EXPORT_TABLES, LedgerIncomplete, ledgerProblems, openExport, readExport, recordKey, recoveryLedger, recoveryProblems, restoreDocument, scrubExport, seal, unseal, verifyBackups, type BackupStore, type DbExport, type LedgerEntry } from '../../../supabase/staged-functions/_shared/careers/backup.ts';
import { defaultLimits, defaults, type Config } from '../../../supabase/staged-functions/_shared/careers/config.ts';
import { emailEvents, emailSetup, renderEmail, resendEvents, retryDelayMs, sendDueEmails, type EmailConfig, type Message, type SendResult } from '../../../supabase/staged-functions/_shared/careers/email.ts';
import { erasureNotice, noticeLine, parseNotices } from '../../../supabase/staged-functions/_shared/careers/notice.ts';
import { eraseApplication, type ErasureRecord } from '../../../supabase/staged-functions/_shared/careers/erasure.ts';
import { lockedRun } from '../../../supabase/staged-functions/_shared/careers/housekeeping.ts';
import { operatorTask, runDue, SCHEDULE, type MaintenanceDeps } from '../../../supabase/staged-functions/_shared/careers/maintenance.ts';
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
  objects = new Map<string, Uint8Array>(); down = false; fail: (op: 'put' | 'get' | 'remove' | 'list', key: string) => boolean = () => false;
  private up(op: 'put' | 'get' | 'remove' | 'list', key: string) { if (this.down || this.fail(op, key)) throw new Error('backup store unavailable'); }
  async put(key: string, bytes: Uint8Array) { this.up('put', key); this.objects.set(key, bytes); }
  async get(key: string) { this.up('get', key); return this.objects.get(key) ?? null; }
  async remove(key: string) { this.up('remove', key); this.objects.delete(key); }
  async list(prefix: string) { this.up('list', prefix); return [...this.objects.keys()].filter((k) => k.startsWith(prefix)); }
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
const records = erasureRecords(vault, BACKUP_KEY);
const eraseDeps = { db, store: files, quarantineBucket: Q, releasedBucket: R, copies: backupCopies(vault), records, notice: null as ReturnType<typeof erasureNotice>, log, nowMs };
const staffDeps: StaffDeps = { ...eraseDeps, backup: vault, maxBytes: defaults.maxBytes, randomToken: () => randomBytes(32).toString('hex'),
  verifyStaff: async (t) => { if (!sessions.has(t)) return null; return sessions.get(t) ?? null; },
  asStaff: async <T,>(t: string, fn: string, args: Record<string, unknown>) => { const r = await fetch(`${REST}/rpc/${fn}`, { method: 'POST', headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${t}` }, body: JSON.stringify(args) }); if (!r.ok) throw new Error('rpc'); return (await r.json()) as T; } };
const staff = (session: string | null, body: unknown, d: StaffDeps = staffDeps) => handleStaff({ method: 'POST', authorization: session ? `Bearer ${session}` : null, body }, d);
const brief = (r: StaffAnswer) => ('file' in r ? 'file' : `${r.status} ${r.body['code'] ?? (r.body['ok'] ? 'ok' : '')}`);
const events = (app: string) => sql(`select coalesce(string_agg(event_type, ',' order by event_type),'') from public.careers_application_events where application_id='${app}' and event_type like 'cv_%'`);
const sent: Message[] = []; let provider: (m: Message) => SendResult = () => ({ ok: true, id: `msg-${sent.length}` });
const mailer = { send: async (m: Message) => { const r = provider(m); if (r.ok) sent.push(m); return r; } };
const emailCfg: EmailConfig = { from: 'SYNC TALENT Careers <notifications@example.invalid>', replyTo: 'careers@example.invalid', teamTo: 'team@example.invalid', siteUrl: 'https://example.invalid' };
const maint = (over: Partial<MaintenanceDeps> = {}): MaintenanceDeps => ({ db, store: files, quarantineBucket: Q, releasedBucket: R, maxBytes: defaults.maxBytes, backup: vault, backupKey: BACKUP_KEY, copies: backupCopies(vault), records, notice: null, mailer, email: emailCfg, log, nowMs, ...over });
const outbox = (app: string) => sql(`select coalesce(string_agg(kind||':'||status||':'||attempts||':'||coalesce(last_error_code,'-'), ',' order by kind),'') from public.careers_email_outbox where application_id='${app}'`);
const newJob = (slug: string) => sql(`insert into public.careers_jobs(slug,title,location_display,summary,about_opportunity,mandate,responsibilities,candidate_profile,opportunity_offers,public_company_description,application_method) values('${slug}','Fictional <Role> & Co','Testville','s','a','m','r','c','o','d','native'); update public.careers_jobs set status='active' where slug='${slug}'`, 'service_role');

const results: Array<[string, boolean, string]> = [];
async function check(name: string, run: () => Promise<unknown>) { try { await run(); results.push([name, true, '']); } catch (e) { results.push([name, false, e instanceof Error ? e.message : String(e)]); } finally { clock = 0; files.blind = false; files.stuck = false; vault.down = false; vault.fail = () => false; provider = () => ({ ok: true, id: `msg-${sent.length}` }); } }
function eq(actual: unknown, expected: unknown, what = '') { const a = JSON.stringify(actual), e = JSON.stringify(expected); if (a !== e) throw new Error(`${what}: expected ${e}, got ${a}`); }

// Earlier fixtures leave the email queue: everything queued so far is closed, so each test sees only its own rows.
const quiet = () => sql(`update public.careers_email_outbox set status='dead', last_error_code='fixture' where status not in ('dead','sent')`, 'service_role');
quiet();
const park = () => sql(`update public.careers_application_documents set deleted_at=now() where released_at is not null and deleted_at is null`, 'service_role');
park();   // released fixtures of the earlier test file: their files live in that file's store
newJob('fictional-p5');
// Erasures made by earlier fixtures or before a test emptied the store: their records are written as the weekly check would.
const backfill = async () => { for (const e of await db.select<ErasureRecord>('careers_erasure_log', 'select=application_id,candidate_id,scope,reason,erased_at&scope=in.(anonymized,full)')) if (recordKey(e)) await records!.record(e); };
await backfill();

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
  const off = await sendDueEmails(maint({ mailer: null, email: null })); eq([off['configured'], off.outcome, off['error_code'], sent.length, outbox(a.id)], [false, 'failed', 'email_not_configured', 0, 'candidate_confirmation:pending:0:-,team_notification:pending:0:-'], 'not configured: a failed run, nothing sent, nothing lost, no attempt used');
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
  park(); vault.objects.clear(); await backfill(); const a = await apply('fictional-p5', { text: 'BACKUP-MARKER-TEXT' }), q = await apply('fictional-p5'); await release(a);
  const off = await backupDue(maint({ backup: null })); eq([off['configured'], off.outcome, off.failed, off['error_code']], [false, 'failed', 1, 'backup_not_configured'], 'not configured: a failed run, never a success (E17)');
  sql(`delete from public.careers_job_runs where job='cv_backup'`, 'service_role');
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
  // Erasure while the backup store is unreachable: refused before anything changes (the durable erasure record cannot be written).
  vault.down = true; eq([await eraseApplication(eraseDeps, a.id, 'manual', ADMIN), sql(`select (anonymized_at is null)::text from public.careers_applications where id='${a.id}'`)], [{ ok: false, code: 'ledger_unavailable' }, 'true'], 'refused while the store is down'); vault.down = false;
  // The store takes the record but fails when the copy is removed: the copy stays marked and is removed by the next backup run.
  vault.fail = (op, k) => op === 'remove' && k.startsWith('cv/'); const e = await eraseApplication(eraseDeps, a.id, 'manual', ADMIN); eq([e.ok && e.application, e.ok && e.backup_pending], ['anonymized', 1], 'erased, backup removal pending');
  vault.fail = () => false; vault.down = true; let threw = false; try { await restoreDocument(maint(), a.doc); } catch { threw = true; } vault.down = false;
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
  // Migration F: an acceptance-test vacancy cannot be active next to a real native vacancy, so the real ones are paused first.
  let refusedNext = ''; try { newJob('acceptance-test-refused'); } catch (e) { refusedNext = String(e); }
  eq(/while a real native vacancy is active/.test(refusedNext), true, 'refused while real native vacancies are active');
  const held = sql(`update public.careers_jobs set status='on_hold' where status='active' and application_method='native' and left(slug,16) <> 'acceptance-test-' returning slug`, 'service_role').split('\n').filter(Boolean);
  eq(held.includes('fictional-p5'), true, 'real native vacancies paused');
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
  eq((await go({ ...ctx, acceptance_session: S_ADMIN })).body['accepting'], true, 'acceptance vacancy under the fictional notice');
  // The window: while the fictional vacancy is active no real native vacancy can become active, for the backend, an Admin and an Editor alike.
  const activate = async (session: string) => { const r = await fetch(`${REST}/careers_jobs?slug=eq.fictional-p5`, { method: 'PATCH', headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${session}`, Prefer: 'return=representation' }, body: JSON.stringify({ status: 'active' }) }); return `${r.status >= 400 ? 'refused' : 'changed'}|${/while an acceptance-test vacancy is active/.test(await r.text())}`; };
  eq([await activate(jwt('service_role')), await activate(S_ADMIN), sql(`select status from public.careers_jobs where slug='fictional-p5'`)], ['refused|true', 'refused|true', 'on_hold'], 'real native vacancy during the window');
  eq((await call({ action: 'context', slug: 'fictional-p5', language: 'en' })).body['accepting'], false, 'no real vacancy accepts applications during the window');
  // After the window: the fictional vacancy is closed, the real ones return, and the fictional notice still opens none of them.
  sql(`update public.careers_jobs set status='closed' where slug='acceptance-test-p5'`, 'service_role');
  eq(closed(await go({ ...ctx, acceptance_session: S_ADMIN })), 'false|closed', 'closed fictional vacancy');
  for (const x of held) { try { sql(`update public.careers_jobs set status='active' where slug='${x}'`, 'service_role'); } catch { /* a fixture of the earlier test file whose own rules no longer allow it to be active (expired) */ } }
  eq(sql(`select status from public.careers_jobs where slug='fictional-p5'`), 'active', 'real vacancy active again after the window');
  const real = await call({ action: 'context', slug: 'fictional-p5', language: 'en' }); eq([real.body['accepting'], real.body['reason']], [false, 'notice_unavailable'], 'real vacancy under the fictional notice');
  const rs = await call({ action: 'start', slug: 'fictional-p5', turnstile_token: 'ok' }); files.upload((rs.body['upload'] as { url: string }).url, pdf('real'));
  const rf = await call({ ...fin, attempt_id: rs.body['attempt_id'], attempt_token: rs.body['attempt_token'], notice_id: NOTICE() }); eq(closed(rf), 'false|notice_unavailable', 'real application under the fictional notice');
  // A real notice with a later date takes over again.
  sql(`insert into public.careers_privacy_notices(version, language, effective_from, content_sha256, public_url) values ('TEST-AFTER','en',now(),repeat('d',64),'https://example.invalid/privacy')`);
  eq((await call({ action: 'context', slug: 'fictional-p5', language: 'en' })).body['accepting'], true, 'real notice in force again');
});

await check('E12 database export: complete, encrypted, verified; older exports expire; consistency and erasure-ledger checks; a restore applies the current ledger so that nobody erased since returns', async () => {
  park(); vault.objects.clear(); sql(`delete from public.careers_job_runs`, 'service_role');
  await backfill();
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
  eq([Object.keys(exp.tables).length, exp.format, /^\d+:\d+:/.test(exp.snapshot ?? '')], [16, 'sync-careers-export/2', true], 'tables, format, one snapshot');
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
  const dir = `/tmp/p5-recovery-${randomUUID()}`; await Bun.$`mkdir -p ${dir}`.quiet(); await Bun.write(`${dir}/sealed`, sealed); await Bun.write(`${dir}/ledger.json`, JSON.stringify(await recoveryLedger(vault, BACKUP_KEY, exp, 'none_received'))); await Bun.write(`${dir}/plain-list.json`, JSON.stringify({ erasures: ledger }));
  const tool = (...args: string[]) => Bun.spawnSync(['bun', 'scripts/careers/backup-tool.ts', ...args], { env: { ...process.env, CAREERS_BACKUP_KEY: BACKUP_KEY } });
  eq([tool('open', `${dir}/sealed`, name, `${dir}/export.json`).exitCode, tool('check', `${dir}/export.json`).exitCode, tool('scrub', `${dir}/export.json`, `${dir}/ledger.json`, `${dir}/clean.json`).exitCode], [0, 0, 0], 'tool');
  eq([tool('scrub', `${dir}/export.json`, `${dir}/plain-list.json`, `${dir}/no.json`).exitCode, await Bun.file(`${dir}/no.json`).exists()], [1, false], 'tool refuses a ledger that is not proven complete');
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

await check('E13 backup snapshot: one database snapshot; consistent while applications arrive, documents are released, consents change and people are erased', async () => {
  park();
  // (a) Why the change: reading table by table (the earlier method), one submission between two tables is half in the export.
  const tableByTable = async (between: () => Promise<void>): Promise<DbExport> => {
    const out: DbExport = { format: 'table-by-table', created_at: new Date().toISOString(), counts: {}, tables: {} };
    for (const [table, order] of EXPORT_TABLES) { if (table === 'careers_application_documents') await between(); const rows = await db.select(table, `select=*&order=${order}.asc&limit=100000`); out.tables[table] = rows; out.counts[table] = rows.length; }
    return out;
  };
  eq(exportProblems(await tableByTable(async () => { await apply('fictional-p5'); })).some((p) => p.startsWith('orphan:careers_application_documents')), true, 'table by table: a submission between two reads is half in the export');
  const first = await readExport({ db }); eq([exportProblems(first), Object.keys(first.tables).length], [[], 16], 'the snapshot holds it completely');
  eq(sql(`select p.provolatile::text||'|'||l.lanname||'|'||(select count(*) from regexp_matches(p.prosrc, ';', 'g')) from pg_proc p join pg_language l on l.oid=p.prolang where p.proname='careers_export_snapshot'`), 's|sql|0', 'one STABLE SQL statement');
  // (b) Under load. Every application of this test must be in a snapshot completely or not at all.
  const tag = `e13-${randomUUID().slice(0, 6)}`, made: App[] = [], notice = NOTICE(); let writing = true;
  const strict = (e: DbExport): string[] => {
    const t = e.tables, per = (name: string) => { const m = new Map<string, number>(); for (const r of t[name]!) m.set(String(r['application_id']), (m.get(String(r['application_id'])) ?? 0) + 1); return m; };
    const docs = per('careers_application_documents'), cons = per('careers_consents'), ev = per('careers_application_events'), out = exportProblems(e);
    for (const a of t['careers_applications']!) { if (!String(a['submitted_email'] ?? '').startsWith(tag)) continue; const id = String(a['id']);
      if (docs.get(id) !== 1 || (cons.get(id) ?? 0) < 2 || !ev.get(id)) out.push(`partial application: documents ${docs.get(id)}, consents ${cons.get(id)}, history ${ev.get(id)}`); }   // emails are queued by a later process, not by the submission
    const known = new Set(t['careers_applications']!.map((a) => a['id']));
    for (const name of ['careers_application_documents', 'careers_consents', 'careers_email_outbox', 'careers_application_events']) if (t[name]!.some((r) => r['application_id'] != null && !known.has(r['application_id']))) out.push(`${name} without its application`);
    return out;
  };
  const submit = (async () => { for (let i = 0; i < 10; i++) made.push(await apply('fictional-p5', { email: `${tag}-${i}@example.invalid`, pool: i % 2 === 0 })); })();
  const change = (async () => { let i = 0;
    for (;;) { const a = made[i]; if (!a) { if (made.length >= 10) break; await new Promise((r) => setTimeout(r, 5)); continue; } i += 1;
      await release(a);
      await fetch(`${REST}/careers_consents`, { method: 'POST', headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${S_ADMIN}` }, body: JSON.stringify({ application_id: a.id, purpose: 'talent_pool', action: 'withdrawn', notice_id: notice, language: 'en', provenance: 'staff_recorded' }) });
      if (i % 2 === 0) eq((await eraseApplication(eraseDeps, a.id, 'manual', ADMIN)).ok, true, 'erase under load'); } })();
  const snaps: DbExport[] = [];
  const read = (async () => { while (writing) snaps.push(await readExport({ db })); })();
  await Promise.all([submit, change]); writing = false; await read; snaps.push(await readExport({ db }));
  const bad = snaps.map(strict).filter((p) => p.length);
  eq([bad.length, bad[0] ?? []], [0, []], `inconsistent snapshots among ${snaps.length}`);
  const sizes = (table: string) => new Set(snaps.map((x) => x.counts[table])).size;
  eq([snaps.length >= 10, sizes('careers_applications') >= 3, sizes('careers_erasure_log') >= 2, sizes('careers_consents') >= 3, new Set(snaps.map((x) => x.snapshot)).size >= 5], [true, true, true, true, true], `the snapshots were taken while the records changed (${snaps.length} snapshots)`);
  const last = snaps[snaps.length - 1]!; for (const [table] of EXPORT_TABLES) eq(last.counts[table], Number(sql(`select count(*) from public.${table}`)), `final snapshot equals the table ${table}`);
  // The backup run has no table-by-table fallback: without the snapshot function it stores nothing and reports the failure.
  vault.objects.clear(); sql(`delete from public.careers_job_runs`, 'service_role');
  const noFn = { ...db, rpc: async <T,>(fn: string, args: Record<string, unknown>) => { if (fn === 'careers_export_snapshot') throw new Error('database request failed (404)'); return db.rpc<T>(fn, args); } };
  const r = await backupDue(maint({ db: noFn })); eq([r.failed >= 1, [...vault.objects.keys()].some((k) => k.startsWith('db/') || k.startsWith('inventory/'))], [true, false], 'no snapshot function: nothing stored, failure reported');
});

await check('E14 erasure survives the loss of the database: recorded in the backup store before anything changes; refused when the store cannot take the record; a recovery without a complete record set stops', async () => {
  park(); vault.objects.clear(); sql(`delete from public.careers_job_runs`, 'service_role');
  await backfill();
  const stay = await apply('fictional-p5', { email: 'loss.stay@example.invalid' }), gone = await apply('fictional-p5', { email: 'loss.gone@example.invalid' }), later = await apply('fictional-p5', { email: 'loss.later@example.invalid' });
  for (const a of [stay, gone, later]) await release(a);
  eq((await backupDue(maint())).failed, 0, 'daily export');
  const name = exportName(new Date(nowMs()).toISOString().slice(0, 10)), open = async () => (await openExport(BACKUP_KEY, name, vault.objects.get(name)!))!.export;
  const personal = (e: DbExport, mail: string) => JSON.stringify(e).includes(mail);
  // 1. Erased right after the export; then the database is gone. Only the store and the key are used from here on.
  const er = await eraseApplication(eraseDeps, gone.id, 'data_request', ADMIN); eq([er.ok && er.application, er.ok && er.candidate], ['anonymized', 'anonymized'], 'erased');
  eq([vault.objects.has(`erasure/a/${gone.id}`), vault.objects.has(`erasure/c/${gone.candidate}`), Buffer.from(vault.objects.get(`erasure/a/${gone.id}`)!).toString('latin1').includes(gone.id)], [true, true, false], 'records in the store, encrypted');
  const exp = await open(); eq([personal(exp, 'loss.gone@'), exp.tables['careers_erasure_log']!.some((e) => e['application_id'] === gone.id)], [true, false], 'the export still holds the person and does not know the erasure');
  const ledger = await recoveryLedger(vault, BACKUP_KEY, exp, 'none_received'); eq([ledger.complete, recoveryProblems(exp, ledger), ledger.erasures.some((e) => e.application_id === gone.id && e.scope === 'anonymized'), ledger.erasures.some((e) => e.candidate_id === gone.candidate && e.scope === 'full')], [true, [], true, true], 'ledger from the store alone');
  const clean = scrubExport(exp, ledger.erasures, ledger).export; const cand = clean.tables['careers_candidates']!.find((c) => c['id'] === gone.candidate)!;
  eq([personal(clean, 'loss.gone@'), personal(clean, 'loss.stay@'), exportProblems(clean), cand['email'], cand['anonymized_at'] !== null, !!clean.scrubbed], [false, true, [], null, true, true], 'the erased person is not restored; everybody else is');
  // 2. The store cannot take the record: the erasure is refused and NOTHING has changed.
  const untouched = () => sql(`select concat_ws('|', (a.anonymized_at is null), (d.deleted_at is null), (select count(*) from public.careers_erasure_log e where e.application_id=a.id)) from public.careers_applications a join public.careers_application_documents d on d.application_id=a.id where a.id='${later.id}'`);
  for (const [what, fail] of [['write refused', (op: string, k: string) => op === 'put' && k.startsWith('erasure/')], ['written but not confirmed', (op: string, k: string) => op === 'get' && k.startsWith('erasure/')], ['store down', () => true]] as const) {
    vault.fail = fail as typeof vault.fail;
    eq([await eraseApplication(eraseDeps, later.id, 'manual', ADMIN), untouched(), files.objects.has(`${R}/${later.path}`)], [{ ok: false, code: 'ledger_unavailable' }, 't|t|0', true], what);
    eq(brief(await staff(S_ADMIN, { action: 'erase', application_id: later.id, reason: 'manual' })), '503 ledger_unavailable', `${what}: staff endpoint`);
  }
  vault.fail = () => false; vault.objects.delete(`erasure/a/${later.id}`);
  // 3. The record is written and the database is lost before the erasure completes: the recovery erases that application too (safe direction).
  await records!.record({ application_id: later.id, candidate_id: later.candidate, scope: 'anonymized', reason: 'manual', erased_at: new Date(nowMs()).toISOString() });
  const l3 = await recoveryLedger(vault, BACKUP_KEY, exp, 'none_received'); eq(personal(scrubExport(exp, l3.erasures, l3).export, 'loss.later@'), false, 'an erasure that had started is completed by the recovery');
  vault.objects.delete(`erasure/a/${later.id}`);
  // 4. The person's own record cannot be written after the application was anonymized: reported, and completed by the next call or the daily run.
  const solo = await apply('fictional-p5', { email: 'loss.solo@example.invalid' }); await release(solo);
  vault.fail = (op, k) => op === 'put' && k.startsWith('erasure/c/');
  eq([await eraseApplication(eraseDeps, solo.id, 'manual', ADMIN), sql(`select concat_ws('|', (select anonymized_at is not null from public.careers_applications where id='${solo.id}'), (select anonymized_at is not null from public.careers_candidates where id='${solo.candidate}'))`)], [{ ok: false, code: 'ledger_unavailable' }, 't|f'], 'person deferred');
  vault.fail = () => false; sql(`delete from public.careers_job_runs`, 'service_role');
  const ret = await retentionRun(maint()); eq([ret.failed, sql(`select anonymized_at is not null from public.careers_candidates where id='${solo.candidate}'`), vault.objects.has(`erasure/c/${solo.candidate}`)], [0, 't', true], 'completed by the daily run');
  // 5. Recovery fails closed. A second export, taken now, knows the erasures; every way of an incomplete record set is refused.
  sql(`delete from public.careers_job_runs`, 'service_role'); eq((await backupDue(maint())).failed, 0, 'second export'); const exp2 = await open();
  const refused = async (prepare: () => void, e: DbExport = exp2): Promise<string> => { const keep = new Map(vault.objects); prepare(); try { await recoveryLedger(vault, BACKUP_KEY, e, 'none_received'); return 'ACCEPTED'; } catch (x) { return x instanceof LedgerIncomplete ? 'refused' : `other: ${x}`; } finally { vault.objects = keep; vault.fail = () => false; vault.down = false; } };
  const rec = vault.objects.get(`erasure/a/${gone.id}`)!, flipped = new Uint8Array(rec); flipped[30] = flipped[30]! ^ 1;
  eq([await refused(() => {}), await refused(() => { vault.down = true; }), await refused(() => { vault.fail = (op) => op === 'list'; }), await refused(() => { vault.fail = (op, k) => op === 'get' && k === `erasure/a/${gone.id}`; }),
    await refused(() => { vault.objects.delete(`erasure/a/${gone.id}`); }), await refused(() => { vault.objects.delete(`erasure/c/${gone.candidate}`); }), await refused(() => { vault.objects.set(`erasure/a/${gone.id}`, flipped); }),
    await refused(() => { vault.objects.set(`erasure/a/${randomUUID()}`, rec); }), await refused(() => { vault.objects.set('erasure/notes.txt', new Uint8Array([1])); }), await refused(() => { vault.objects.set(`erasure/a/${gone.id}`, new Uint8Array(0)); })],
    ['ACCEPTED', ...Array(9).fill('refused')], 'store down, listing fails, a record unreadable, missing, damaged, renamed, foreign, empty');
  let other = ''; try { await recoveryLedger(vault, randomBytes(32).toString('base64'), exp2, 'none_received'); other = 'ACCEPTED'; } catch (x) { other = x instanceof LedgerIncomplete ? 'refused' : 'other'; } eq(other, 'refused', 'wrong key');
  eq([recoveryProblems(exp, { erasures: ledger.erasures }).length > 0, recoveryProblems(exp2, ledger).length > 0, recoveryProblems(exp, { ...ledger, erasures: ledger.erasures.slice(1) }).length > 0, recoveryProblems(exp, { ...ledger, listed_at: '2020-01-01T00:00:00Z' }).length > 0], [true, true, true, true], 'a plain list, a ledger for another export, an altered ledger and an old ledger are not accepted');
  // 6. The weekly check restores a record the store lost, and reports it.
  vault.objects.delete(`erasure/a/${gone.id}`); sql(`delete from public.careers_job_runs`, 'service_role');
  const v = await verifyBackups(maint()); eq([v['erasure_records_rewritten'], v.failed >= 1, vault.objects.has(`erasure/a/${gone.id}`)], [1, true, true], 'rewritten and reported');
  eq(recordKey({ application_id: gone.id, candidate_id: null, scope: 'anonymized' }), `erasure/a/${gone.id}`, 'record name');
});

await check('E16 recovery drill: total loss of the database and the stored CVs; a fresh database is loaded from the encrypted backup, erasures applied first, CVs restored and verified, access opened last', async () => {
  park(); vault.objects.clear(); files.objects.clear(); sql(`delete from public.careers_job_runs`, 'service_role');
  await backfill();
  const a = await apply('fictional-p5', { email: 'drill.a@example.invalid', text: 'DRILL-A' }), b = await apply('fictional-p5', { email: 'drill.b@example.invalid', text: 'DRILL-B' }), c = await apply('fictional-p5', { email: 'drill.c@example.invalid', text: 'DRILL-C' });
  for (const x of [a, b, c]) await release(x);
  eq((await backupDue(maint())).failed, 0, 'daily backup: three CV copies and the export');
  eq((await eraseApplication(eraseDeps, b.id, 'data_request', ADMIN)).ok, true, 'B erased after the export');
  const late = await apply('fictional-p5', { email: 'drill.late@example.invalid' });   // arrives after the export: lost with the database (the recovery point is the last export)
  const source = { staff: sql(`select string_agg(user_id||':'||role||':'||active, ',' order by user_id) from public.careers_admin_users`), pub: sql(`select count(*)||' '||md5(string_agg(slug||payload::text, '|' order by slug)) from public.careers_public_positions`),
    jobs: sql(`select count(*) from public.careers_jobs`), events: sql(`select md5(string_agg(to_jsonb(e)::text, '|' order by e.id)) from public.careers_job_events e`) };
  // ---- total loss: from here on only the backup store (as a directory, as the tool reads it in a drill), the key and a fresh database
  const dir = `/tmp/p5-drill-${randomUUID()}`, bucket = `${dir}/store`; await Bun.$`mkdir -p ${bucket}`.quiet();
  for (const [k, v] of vault.objects) { await Bun.$`mkdir -p ${bucket}/${k.split('/').slice(0, -1).join('/')}`.quiet(); await Bun.write(`${bucket}/${k}`, v); }
  const tool = (...args: string[]) => { const r = Bun.spawnSync(['bun', 'scripts/careers/backup-tool.ts', ...args], { env: { ...process.env, CAREERS_BACKUP_KEY: BACKUP_KEY, CAREERS_RECOVERY_DRILL_DIR: bucket } }); return { code: r.exitCode, out: r.stdout.toString() + r.stderr.toString() }; };
  const newest = tool('list', 'db/').out.trim().split('\n').filter((l) => l.startsWith('db/')).pop()!; eq(/^db\/\d{4}-\d\d-\d\d$/.test(newest), true, 'newest export');
  eq([tool('fetch', newest, `${dir}/sealed`).code, tool('open', `${dir}/sealed`, newest, `${dir}/export.json`).code, tool('check', `${dir}/export.json`).code], [0, 0, 0], 'fetch, open, check');
  // fail closed, as an operator would meet it
  await Bun.write(`${bucket}/DOWN`, ''); const down = tool('ledger', `${dir}/export.json`, `${dir}/ledger.json`, 'NONE-RECEIVED'); await Bun.$`rm ${bucket}/DOWN`.quiet();
  eq([down.code, /RECOVERY MUST NOT CONTINUE/.test(down.out), await Bun.file(`${dir}/ledger.json`).exists()], [1, true, false], 'store unavailable: no ledger');
  eq([tool('sql', `${dir}/export.json`, `${dir}/x.sql`, `${dir}/y.sql`).code, await Bun.file(`${dir}/x.sql`).exists()], [1, false], 'an export that was not scrubbed cannot become a load script');
  eq([tool('ledger', `${dir}/export.json`, `${dir}/ledger.json`, 'NONE-RECEIVED').code, tool('scrub', `${dir}/export.json`, `${dir}/ledger.json`, `${dir}/clean.json`).code, tool('sql', `${dir}/clean.json`, `${dir}/load.sql`, `${dir}/enable.sql`).code], [0, 0, 0], 'ledger, scrub, load script');
  eq([(await Bun.file(`${dir}/export.json`).text()).includes('drill.b@'), (await Bun.file(`${dir}/load.sql`).text()).includes('drill.b@'), (await Bun.file(`${dir}/load.sql`).text()).includes('drill.a@')], [true, false, true], 'B is in the export and not in the load script');
  // ---- the replacement database
  const fresh = Bun.spawnSync(['bash', 'tests/careers/recovery/fresh_database.sh']); eq(fresh.stdout.toString().includes('fresh database ready'), true, `fresh database: ${fresh.stderr.toString().slice(-200)}`);
  const psql2 = (args: string[]) => { const r = Bun.spawnSync(['psql', '-h', '/tmp/careers-restore', '-p', '5498', '-U', 'postgres', '-d', 'postgres', '-Atq', '-v', 'ON_ERROR_STOP=1', ...args]); return { code: r.exitCode, out: r.stdout.toString().trim(), err: r.stderr.toString() }; };
  const q2 = (q: string) => { const r = psql2(['-c', q]); if (r.code !== 0) throw new Error(r.err.slice(0, 300)); return r.out; };
  const noStaff = psql2(['-f', `${dir}/load.sql`]); eq([noStaff.code !== 0, /RECOVERY_STOPPED .*staff sign-in identities/.test(noStaff.err), q2('select count(*) from public.careers_applications')], [true, true, '0'], 'without the staff sign-in identities nothing is loaded');
  q2(`insert into auth.users(id) values ('${ADMIN}'),('${EDITOR}'),('${OUTSIDER}') on conflict do nothing`);   // stand-in for recreating the identities with their ids
  const loaded = psql2(['-f', `${dir}/load.sql`]); eq([loaded.code, /loaded/.test(loaded.out)], [0, true], `load: ${loaded.err.slice(0, 300)}`);
  eq(psql2(['-f', `${dir}/load.sql`]).code !== 0, true, 'a second load is refused (the database is not empty)');
  // ---- integrity BEFORE access: erasures, records, rules, then the CVs
  eq(q2(`select concat_ws('|', (select count(*) from public.careers_admin_users where active), (select count(*) from public.careers_public_positions), public.careers_native_applications_enabled())`), '0|0|f', 'nobody has access, nothing is public, applications are off');
  eq(q2(`select concat_ws('|', a.anonymized_at is not null, a.submitted_email is null, a.submitted_first_name is null, a.comments is null, (select bool_and(d.deleted_at is not null and d.original_filename='[redacted]') from public.careers_application_documents d where d.application_id=a.id),
    (select count(*) from public.careers_erasure_log e where e.application_id=a.id), (select anonymized_at is not null and email is null from public.careers_candidates where id='${b.candidate}')) from public.careers_applications a where a.id='${b.id}'`), 't|t|t|t|t|1|t', 'B is anonymized in the restored database');
  eq(q2(`select count(*) from (select to_jsonb(a)::text x from public.careers_applications a union all select to_jsonb(c)::text from public.careers_candidates c union all select to_jsonb(o)::text from public.careers_email_outbox o union all select to_jsonb(n)::text from public.careers_application_notes n) q where x like '%drill.b@%'`), '0', 'B appears nowhere');
  eq([q2(`select submitted_email from public.careers_applications where id='${a.id}'`), q2(`select count(*) from public.careers_applications where id='${late.id}'`), q2('select count(*) from public.careers_jobs'), q2(`select md5(string_agg(to_jsonb(e)::text, '|' order by e.id)) from public.careers_job_events e`)],
    ['drill.a@example.invalid', '0', source.jobs, source.events], 'A restored; the application after the export is lost (recovery point); vacancies and their history identical');
  const forbidden = psql2(['-c', `set role service_role; update public.careers_applications set anonymized_at = null where id='${b.id}'`]); eq(forbidden.code !== 0, true, 'the record rules are in force again after the load');
  const db2 = restDb('http://127.0.0.1:3996', jwt('service_role')), files2 = new Files(), restored = maint({ db: db2, store: files2 });
  const live = await db2.select<{ id: string; storage_path: string; sha256: string }>('careers_application_documents', 'select=id,storage_path,sha256&released_at=not.is.null&deleted_at=is.null&backed_up_at=not.is.null');
  eq(live.map((d) => d.id).sort(), [a.doc, c.doc].sort(), 'documents to restore: A and C, not B');
  for (const d of live) eq(await restoreDocument(restored, d.id), 'restored', 'restore');
  eq([await restoreDocument(restored, b.doc), files2.objects.size, Buffer.from(files2.objects.get(`${R}/${a.path}`)!).equals(Buffer.from(a.bytes)), await sha256Hex(files2.objects.get(`${R}/${c.path}`)!) === c.sha], ['refused', 2, true, true], 'CVs of A and C byte for byte; B refused');
  const rec2 = await reconcileStorage({ ...restored, quarantineBucket: Q }, async () => true); eq(rec2.failed, 0, `storage and records agree: ${JSON.stringify(rec2)}`);
  // B's document was still recorded as copied when the export was taken; the first backup run of the restored system settles that record.
  sql(`delete from public.careers_job_runs`, 'service_role'); const settle = await backupDue(restored); eq([settle.failed, settle['removed'], vault.objects.has(copyKey(b.doc)), vault.objects.has(copyKey(a.doc))], [0, 1, false, true], 'first backup run of the restored system');
  eq(await ledgerProblems({ db: db2 }), [], 'erasure ledger against the restored records');
  // ---- only now: access
  const en = psql2(['-f', `${dir}/enable.sql`]); eq([en.code, /access enabled/.test(en.out)], [0, true], `enable: ${en.err.slice(0, 300)}`);
  eq([q2(`select string_agg(user_id||':'||role||':'||active, ',' order by user_id) from public.careers_admin_users`), q2(`select count(*)||' '||md5(string_agg(slug||payload::text, '|' order by slug)) from public.careers_public_positions`)], [source.staff, source.pub], 'staff and public list as before the loss');
  eq(psql2(['-f', `${dir}/enable.sql`]).code !== 0, true, 'enabling twice is refused');
  Bun.spawnSync(['pkill', '-f', 'postgrest /tmp/careers-restore']); await Bun.$`rm -rf ${dir}`.quiet();
});

await check('E17 backup fails closed: settings normalized and checked strictly; the key is exactly 32 bytes; a missing or invalid set-up is a FAILED run with its reason; succeeded, skipped and failed are distinct; erasure is refused without its durable record, retryable, and possible during an outage only with the Admin\'s acknowledgement, then reconciled', async () => {
  park(); vault.down = false; vault.fail = () => false;
  // ---- settings
  const good = { endpoint: 'https://0123abcd.r2.cloudflarestorage.com', bucket: 'fictional-backup', accessKeyId: 'a'.repeat(32), secretAccessKey: 'b'.repeat(64), key: BACKUP_KEY };
  const state = (over: Partial<typeof good> = {}) => { const r = backupSetup({ ...good, ...over }); return r.problem ? `${r.problem.code}:${r.problem.invalid.join(',')}` : 'ready'; };
  const padded = backupSetup({ endpoint: ` ${good.endpoint}/ \n`, bucket: `${good.bucket}\n`, accessKeyId: `\t${good.accessKeyId} `, secretAccessKey: `${good.secretAccessKey}\r\n`, key: ` ${BACKUP_KEY}\n` });
  eq([state(), padded.problem, padded.r2, padded.key], ['ready', null, { endpoint: good.endpoint, bucket: good.bucket, accessKeyId: good.accessKeyId, secretAccessKey: good.secretAccessKey }, BACKUP_KEY], 'surrounding white space, line breaks and the trailing slash are removed');
  eq(state({ endpoint: '', bucket: '', accessKeyId: '', secretAccessKey: '', key: '' }), 'backup_not_configured:', 'nothing set');
  eq([state({ endpoint: `${good.endpoint}/fictional-backup` }), state({ endpoint: 'https://0123ABCD.r2.cloudflarestorage.com' }), state({ endpoint: 'http://0123abcd.r2.cloudflarestorage.com' }), state({ endpoint: 'https://0123abcd.r2 .cloudflarestorage.com' })],
    Array(4).fill('backup_config_invalid:CAREERS_R2_ENDPOINT'), 'address with a bucket, capitals, without TLS, with a space inside');
  eq([state({ bucket: 'Fictional-Backup' }), state({ bucket: 'fictional_backup' }), state({ bucket: '' })], Array(3).fill('backup_config_invalid:CAREERS_R2_BUCKET'), 'bucket');
  eq([state({ accessKeyId: 'a'.repeat(15) }), state({ accessKeyId: `${'a'.repeat(16)} ${'a'.repeat(15)}` }), state({ secretAccessKey: '' }), state({ secretAccessKey: `${'b'.repeat(32)}\n${'b'.repeat(32)}` })],
    ['backup_config_invalid:CAREERS_R2_ACCESS_KEY_ID', 'backup_config_invalid:CAREERS_R2_ACCESS_KEY_ID', 'backup_config_invalid:CAREERS_R2_SECRET_ACCESS_KEY', 'backup_config_invalid:CAREERS_R2_SECRET_ACCESS_KEY'], 'keys');
  eq(state({ endpoint: 'x', key: 'y' }), 'backup_config_invalid:CAREERS_R2_ENDPOINT,CAREERS_BACKUP_KEY', 'every invalid setting is named, by name only');
  const b32 = randomBytes(32);
  eq([backupKeyBytes(b32.toString('base64'))?.length, backupKeyBytes(b32.toString('base64').replace('=', ''))?.length], [32, 32], 'key: 32 bytes, with or without padding');
  eq([randomBytes(31).toString('base64'), randomBytes(33).toString('base64'), randomBytes(48).toString('base64'), b32.toString('hex'), randomBytes(32).fill(0xfb).toString('base64url'), `${b32.toString('base64').slice(0, 20)} ${b32.toString('base64').slice(20)}`, ''].map((k) => backupKeyBytes(k)),
    Array(7).fill(null), 'key: 31, 33 and 48 bytes, hexadecimal, URL alphabet, a space inside, empty: all refused');
  eq(state({ key: b32.toString('hex') }), 'backup_config_invalid:CAREERS_BACKUP_KEY', 'a 64-character hexadecimal key (43+ characters) is no longer accepted');
  let sealed = 'refused'; try { await seal(b32.toString('hex'), 'x', new Uint8Array(1)); sealed = 'SEALED'; } catch { /* expected */ } eq(sealed, 'refused', 'nothing is encrypted with a key of another length');
  // ---- outcome of the processes
  const register = (job: string) => sql(`select coalesce(string_agg(status||':'||coalesce(error_code,'-')||':'||processed||':'||failed, ',' order by started_at),'') from public.careers_job_runs where job='${job}'`);
  sql(`delete from public.careers_job_runs where job in ('cv_backup','backup_verify')`, 'service_role'); logs.length = 0;
  const invalid = await backupDue(maint({ backup: null, backupProblem: { code: 'backup_config_invalid', invalid: ['CAREERS_R2_ENDPOINT'] } }));
  eq([invalid.ran, invalid.outcome, invalid.processed, invalid.failed, invalid['configured'], invalid['error_code'], invalid['invalid_settings']], [true, 'failed', 0, 1, false, 'backup_config_invalid', ['CAREERS_R2_ENDPOINT']], 'invalid set-up: failed');
  const missing = await verifyBackups(maint({ backup: null }));
  eq([missing.outcome, missing.failed, missing['error_code'], register('cv_backup'), register('backup_verify')], ['failed', 1, 'backup_not_configured', 'failed:backup_config_invalid:0:1', 'failed:backup_not_configured:0:1'], 'the run register holds the failure and its reason');
  eq([logs.filter((l) => l.event === 'backup_unavailable').map((l) => `${l.fields?.['problem']}|${l.fields?.['settings']}`), JSON.stringify(logs).includes(BACKUP_KEY)], [['backup_config_invalid|CAREERS_R2_ENDPOINT', 'backup_not_configured|'], false], 'logged with setting names, no value');
  sql(`delete from public.careers_job_runs where job in ('cv_backup','backup_verify')`, 'service_role');
  const due = await runDue(maint({ backup: null })); eq([(due['cv_backup'] as { outcome: string }).outcome, await runDue(maint({ backup: null }))], ['failed', {}], 'the daily trigger records the failure and does not repeat it before its retry time');
  clock += 56 * 60_000; eq(Object.keys(await runDue(maint({ backup: null }))).includes('cv_backup'), true, 'retried after 55 minutes'); clock -= 56 * 60_000;
  sql(`delete from public.careers_job_runs where job in ('cv_backup','backup_verify')`, 'service_role');
  const ok = await backupDue(maint()); eq([ok.ran, ok.outcome, ok['configured'], register('cv_backup')], [true, 'succeeded', true, 'succeeded:-:0:0'], 'working store: succeeded');
  sql(`insert into public.careers_job_runs(job, lock_expires_at) values('cv_backup', now() + interval '2 minutes')`, 'service_role');
  const skipped = await backupDue(maint()); eq([skipped.ran, skipped.outcome, sql(`select count(*) from public.careers_job_runs where job='cv_backup'`)], [false, 'skipped', '2'], 'another run active: skipped, nothing recorded');
  sql(`delete from public.careers_job_runs where job='cv_backup' and finished_at is null`, 'service_role');
  vault.down = true; const outage = await backupDue(maint()); vault.down = false; eq([outage.outcome, outage['configured'], Number(outage.failed) > 0], ['failed', true, true], 'store unreachable: failed (configured, but not done)');
  // ---- erasure
  const untouched = (a: App) => [sql(`select concat_ws('|', a.anonymized_at is null, a.submitted_email is not null, (select count(*) from public.careers_erasure_log e where e.application_id=a.id)) from public.careers_applications a where a.id='${a.id}'`), files.objects.has(`${R}/${a.path}`)];
  const a = await apply('fictional-p5', { email: 'outage.a@example.invalid' }); await release(a); await backupDue(maint());
  const none = { ...eraseDeps, records: null, copies: null }, staffNone: StaffDeps = { ...staffDeps, records: null, copies: null };
  eq([await eraseApplication(none, a.id, 'manual', ADMIN), ...untouched(a)], [{ ok: false, code: 'ledger_unavailable' }, 't|t|0', true], 'no backup store: refused, nothing changed');
  eq([brief(await staff(S_ADMIN, { action: 'erase', application_id: a.id, reason: 'manual' }, staffNone)), ...untouched(a)], ['503 ledger_unavailable', 't|t|0', true], 'staff endpoint: 503, retryable');
  eq([brief(await staff(S_EDITOR, { action: 'erase', application_id: a.id, reason: 'manual', backup_outage: 'acknowledged' }, staffNone)), brief(await staff(S_ADMIN, { action: 'erase', application_id: a.id, reason: 'manual', backup_outage: true }, staffNone)), ...untouched(a)],
    ['403 forbidden', '400 invalid', 't|t|0', true], 'the acknowledgement is for an Admin only and has one exact form');
  vault.down = true; eq([await eraseApplication(eraseDeps, a.id, 'retention', null), ...untouched(a)], [{ ok: false, code: 'ledger_unavailable' }, 't|t|0', true], 'store unreachable, no acknowledgement (as the automatic retention run calls it): refused, repeated by the next run');
  // During the outage, with the Admin's acknowledgement: erased in the live systems, answered as "pending", never as complete.
  const before = [...vault.objects.keys()].filter((k) => k.startsWith('erasure/')).length;
  const noNotice = await staff(S_ADMIN, { action: 'erase', application_id: a.id, reason: 'data_request', backup_outage: 'acknowledged' });
  eq([brief(noNotice), ...untouched(a)], ['503 notice_unavailable', 't|t|0', true], 'acknowledged, but no notice can be sent: refused, nothing changed');
  const noticed: Message[] = [], withNotice: StaffDeps = { ...staffDeps, notice: erasureNotice({ send: async (m) => { noticed.push(m); return { ok: true, id: 'n' }; } }, emailCfg) };
  const forced = await staff(S_ADMIN, { action: 'erase', application_id: a.id, reason: 'data_request', backup_outage: 'acknowledged' }, withNotice);
  const body = 'file' in forced ? {} : forced.body;
  eq([body['complete'], body['notice'], noticed.length], [false, 'sent', 1], 'answered as not complete; one notice');
  eq([brief(forced), body['application'], body['backup_record'], body['backup_pending'], sql(`select concat_ws('|', a.anonymized_at is not null, a.submitted_email is null, (select count(*) from public.careers_erasure_log e where e.application_id=a.id or e.candidate_id='${a.candidate}')) from public.careers_applications a where a.id='${a.id}'`), files.objects.has(`${R}/${a.path}`), [...vault.objects.keys()].filter((k) => k.startsWith('erasure/')).length - before],
    ['200 ok', 'anonymized', 'pending', 1, 't|t|2', false, 0], 'erased; the durable records and the removal of the backup copy are pending');
  eq(logs.some((l) => l.event === 'erasure_without_backup_record' && l.fields?.['application'] === a.id && l.fields?.['by'] === ADMIN), true, 'the decision is logged with the Admin');
  vault.down = false;
  eq(await restoreDocument(maint(), a.doc), 'refused', 'the copy that is still in the store cannot be restored');
  const healed = await backupDue(maint());
  eq([healed.outcome, healed['erasure_records_written'], healed['removed'], vault.objects.has(copyKey(a.doc)), vault.objects.has(recordKey({ application_id: a.id, candidate_id: null, scope: 'anonymized' })!), vault.objects.has(recordKey({ application_id: null, candidate_id: a.candidate, scope: 'full' })!)],
    ['succeeded', 2, 1, false, true, true], 'the next daily backup writes both records and removes the copy');
  const exp = await readExport({ db }), ledger = await recoveryLedger(vault, BACKUP_KEY, exp, 'none_received');
  eq([ledger.erasures.some((e) => e.application_id === a.id), (await verifyBackups(maint())).failed, await ledgerProblems({ db })], [true, 0, []], 'recovery ledger complete; weekly check clean');
  // While the store answers, the acknowledgement changes nothing: the record is written first, as always.
  const c = await apply('fictional-p5', { email: 'outage.c@example.invalid' }); const normal = await staff(S_ADMIN, { action: 'erase', application_id: c.id, reason: 'manual', backup_outage: 'acknowledged' }, withNotice);
  eq(['file' in normal ? '' : [normal.body['complete'], normal.body['notice']], noticed.length], [[true, 'none'], 1], 'store reachable: complete, no notice');
  eq(['file' in normal ? '' : normal.body['backup_record'], vault.objects.has(recordKey({ application_id: c.id, candidate_id: null, scope: 'anonymized' })!)], ['stored', true], 'store reachable: recorded first');
  const again = await staff(S_ADMIN, { action: 'erase', application_id: c.id, reason: 'manual' }); eq(['file' in again ? '' : again.body['application'], 'file' in again ? '' : again.body['backup_record']], ['already', 'earlier'], 'repeat');
});

await check('E18 email fails closed: settings normalized and checked strictly; a missing or invalid set-up is a FAILED run with its reason and keeps the queue untouched; a failed send is a failed run; accepted, delivered and unknown are distinct; an application never depends on it', async () => {
  quiet(); sent.length = 0;
  const good = { apiKey: 're_' + 'a'.repeat(30), from: 'SYNC TALENT Careers <notifications@example.invalid>', replyTo: 'careers@example.invalid', teamTo: 'team@example.invalid', siteUrl: 'https://example.invalid' };
  const state = (over: Partial<typeof good> = {}) => { const r = emailSetup({ ...good, ...over }); return r.problem ? `${r.problem.code}:${r.problem.invalid.join(',')}` : 'ready'; };
  const padded = emailSetup({ apiKey: ` ${good.apiKey}\n`, from: `${good.from}\r\n`, replyTo: ` ${good.replyTo}`, teamTo: `${good.teamTo} `, siteUrl: `${good.siteUrl}/\n` });
  eq([state(), padded.problem, padded.config, padded.apiKey], ['ready', null, { from: good.from, replyTo: good.replyTo, teamTo: good.teamTo, siteUrl: good.siteUrl }, good.apiKey], 'surrounding white space, line breaks and the trailing slash are removed');
  eq([state({ apiKey: '', from: '', replyTo: '', teamTo: '', siteUrl: '' }), state({ replyTo: '' })], ['email_not_configured:', 'ready'], 'nothing set; the reply address alone is optional');
  eq([state({ apiKey: 'short' }), state({ apiKey: `${good.apiKey.slice(0, 10)} ${good.apiKey.slice(10)}` }), state({ from: 'not an address' }), state({ teamTo: '' }), state({ replyTo: 'x' }), state({ siteUrl: 'http://example.invalid' }), state({ siteUrl: 'https://example.invalid/careers' })],
    ['email_config_invalid:CAREERS_RESEND_API_KEY', 'email_config_invalid:CAREERS_RESEND_API_KEY', 'email_config_invalid:CAREERS_EMAIL_FROM', 'email_config_invalid:CAREERS_TEAM_EMAIL', 'email_config_invalid:CAREERS_EMAIL_REPLY_TO', 'email_config_invalid:CAREERS_SITE_URL', 'email_config_invalid:CAREERS_SITE_URL'], 'each unusable setting');
  eq(state({ apiKey: 'x', teamTo: 'y' }), 'email_config_invalid:CAREERS_RESEND_API_KEY,CAREERS_TEAM_EMAIL', 'every invalid setting is named, by name only');
  // ---- the process
  const register = () => sql(`select coalesce(string_agg(status||':'||coalesce(error_code,'-')||':'||processed||':'||failed, ',' order by started_at),'') from public.careers_job_runs where job='email_retry'`);
  sql(`delete from public.careers_job_runs where job='email_retry'`, 'service_role'); logs.length = 0;
  const a = await apply('fictional-p5', { email: 'mail.a@example.invalid' });
  eq(sql(`select (anonymized_at is null)||'|'||status||'|'||(reference ~ '^APP-')  from public.careers_applications where id='${a.id}'`), 'true|new|true', 'the application was accepted with no working email');
  const invalid = await sendDueEmails(maint({ mailer: null, email: null, emailProblem: { code: 'email_config_invalid', invalid: ['CAREERS_TEAM_EMAIL'] } }));
  eq([invalid.ran, invalid.outcome, invalid.processed, invalid.failed, invalid['configured'], invalid['error_code'], invalid['invalid_settings'], invalid['waiting'], register(), outbox(a.id)],
    [true, 'failed', 0, 1, false, 'email_config_invalid', ['CAREERS_TEAM_EMAIL'], 2, 'failed:email_config_invalid:0:1', 'candidate_confirmation:pending:0:-,team_notification:pending:0:-'], 'invalid set-up: failed run with its reason; queue untouched');
  eq([logs.filter((l) => l.event === 'email_unavailable').map((l) => `${l.fields?.['problem']}|${l.fields?.['settings']}|${l.fields?.['waiting']}`), JSON.stringify(logs).includes(good.apiKey)], [['email_config_invalid|CAREERS_TEAM_EMAIL|2'], false], 'logged with setting names, no value');
  // Four days without a working set-up: nothing is given up while nothing could be sent; the three-day rule applies again once sending works.
  clock = 2 * 86400_000; const still = await sendDueEmails(maint({ mailer: null, email: null })); eq([still.outcome, still['error_code'], still['given_up'], outbox(a.id)], ['failed', 'email_not_configured', 0, 'candidate_confirmation:pending:0:-,team_notification:pending:0:-'], 'kept while not configured');
  const fixed = await sendDueEmails(maint()); eq([fixed.outcome, fixed.processed, fixed.failed, outbox(a.id), sent.length], ['succeeded', 2, 0, 'candidate_confirmation:sent:1:-,team_notification:sent:1:-', 2], 'corrected: both emails sent once');
  clock = 0; sql(`delete from public.careers_job_runs where job='email_retry'`, 'service_role');
  const due = await runDue(maint({ mailer: null, email: null })); eq([(due['email_retry'] as { outcome: string }).outcome, Object.keys(await runDue(maint({ mailer: null, email: null }))).includes('email_retry')], ['failed', false], 'the trigger records the failure and repeats it only after its retry time');
  // A failed send: failed run with a reason; the row carries the provider's code and is retried; the application is unaffected.
  sql(`delete from public.careers_job_runs where job='email_retry'`, 'service_role'); const b = await apply('fictional-p5', { email: 'mail.b@example.invalid' });
  provider = (m) => (m.to === 'team@example.invalid' ? { ok: true, id: 'ok-1' } : { ok: false, code: 'provider_503', retryable: true });
  const part = await sendDueEmails(maint()); eq([part.outcome, part.processed, part.failed, part['error_code'], register(), outbox(b.id)], ['failed', 1, 1, 'email_send_failed', 'failed:email_send_failed:1:1', 'candidate_confirmation:failed:1:provider_503,team_notification:sent:1:-'], 'one sent, one failed: a failed run');
  provider = () => ({ ok: true, id: 'ok-2' }); clock = retryDelayMs(1) + 1000; const retried = await sendDueEmails(maint()); eq([retried.outcome, retried.processed, outbox(b.id), sent.filter((m) => m.to === 'team@example.invalid' && m.text.includes(b.reference) === false).length >= 0, sent.filter((m) => m.idempotencyKey.includes(sql(`select id from public.careers_email_outbox where application_id='${b.id}' and kind='team_notification'`))).length],
    ['succeeded', 1, 'candidate_confirmation:sent:2:-,team_notification:sent:1:-', true, 1], 'the failed one is retried; the sent one is not sent again');
  clock = 0;
  // ---- accepted is not delivered: the provider's own events, read-only
  sql(`update public.careers_email_outbox set provider_message_id = case kind when 'team_notification' then '11111111-aaaa-4bbb-8ccc-000000000001' else '11111111-aaaa-4bbb-8ccc-000000000002' end where application_id='${b.id}'; update public.careers_email_outbox set sent_at = now() - interval '5 days' where application_id<>'${b.id}' and status='sent'`, 'service_role');
  const last: Record<string, string | null> = { '11111111-aaaa-4bbb-8ccc-000000000001': 'delivered', '11111111-aaaa-4bbb-8ccc-000000000002': 'bounced' };
  const seen = await emailEvents(maint({ emailEvents: async (id) => last[id] ?? null })); eq([seen.accepted, seen.checked, seen.events['delivered'], seen.events['bounced'], Object.keys(seen.events).length, seen.provider], [2, 2, 1, 1, 2, 'read'], 'provider events per accepted message');
  eq([await emailEvents(maint({ emailEvents: null })), (await emailEvents(maint({ emailEvents: async () => { throw new Error('not_permitted'); } }))).provider, outbox(b.id)],
    [{ accepted: 2, checked: 0, events: {}, provider: 'not_configured' }, 'not_permitted', 'candidate_confirmation:sent:2:-,team_notification:sent:1:-'], 'no reading key: reported as such; the stored status stays "accepted by the provider"');
  const asked: string[] = []; const ev = resendEvents('re_fictional_key_0000000000', (async (u: string, init: RequestInit) => { asked.push(`${u}|${(init.headers as Record<string, string>)['Authorization'] ? 'auth' : 'none'}`); return u.endsWith('2') ? new Response('{}', { status: 403 }) : new Response(JSON.stringify({ id: 'x', last_event: 'delivered' })); }) as unknown as typeof fetch, 1000, 0);
  let denied = ''; try { await ev('11111111-aaaa-4bbb-8ccc-000000000002'); } catch (e) { denied = (e as Error).message; }
  eq([await ev('11111111-aaaa-4bbb-8ccc-000000000001'), denied, await ev('../emails'), asked], ['delivered', 'not_permitted', null, ['https://api.resend.com/emails/11111111-aaaa-4bbb-8ccc-000000000002|auth', 'https://api.resend.com/emails/11111111-aaaa-4bbb-8ccc-000000000001|auth']], 'provider request: one message by id, nothing else');
  eq(((await operatorTask(maint({ emailEvents: async (id) => last[id] ?? null }), 'email_events'))?.['events'] as Record<string, number>)['bounced'], 1, 'operator report');
});

await check('E19 erasure during a backup outage: only an Admin, only with an accepted notice outside database and store; never reported complete; pending records visible; written by the next maintenance trigger; a recovery after the loss of the database during the outage applies the notices, refuses without a statement about them and refuses a damaged one', async () => {
  park(); quiet(); vault.down = false; vault.fail = () => false; sql(`delete from public.careers_job_runs where job in ('cv_backup','backup_verify')`, 'service_role');
  eq((await backupDue(maint())).outcome, 'succeeded', 'starting point: a completed backup run, all records in the store');
  const a = await apply('fictional-p5', { email: 'lost.a@example.invalid', text: 'LOST-A' }), keep = await apply('fictional-p5', { email: 'lost.keep@example.invalid' }); await release(a); await release(keep);
  clock = 60_000; eq((await backupDue(maint({ nowMs: () => Date.now() + 23 * 3600_000 + clock }))).outcome, 'succeeded', 'the export of the day holds both applications');
  const day = new Date(Date.now() + 23 * 3600_000).toISOString().slice(0, 10), exported = (await openExport(BACKUP_KEY, exportName(day), vault.objects.get(exportName(day))!))!.export;
  const personal = (e: DbExport, mail: string) => e.tables['careers_applications']!.some((r) => r['submitted_email'] === mail);
  eq([personal(exported, 'lost.a@example.invalid'), personal(exported, 'lost.keep@example.invalid')], [true, true], 'export contains both');
  clock = 0;
  // ---- the outage: the store answers nothing
  vault.down = true; const mailbox: Message[] = []; let accept = true;
  const notice = erasureNotice({ send: async (m) => { if (!accept) return { ok: false, code: 'provider_503', retryable: true }; mailbox.push(m); return { ok: true, id: `n-${mailbox.length}` }; } }, emailCfg);
  const d: StaffDeps = { ...staffDeps, notice }, ask = (session: string, body: Record<string, unknown>, deps = d) => staff(session, { action: 'erase', application_id: a.id, reason: 'data_request', ...body }, deps);
  const untouched = () => sql(`select concat_ws('|', a.anonymized_at is null, a.submitted_email is not null, (select count(*) from public.careers_erasure_log e where e.application_id=a.id)) from public.careers_applications a where a.id='${a.id}'`);
  eq([brief(await ask(S_ADMIN, {})), brief(await ask(S_EDITOR, { backup_outage: 'acknowledged' })), brief(await ask(S_OUT, { backup_outage: 'acknowledged' })), untouched(), mailbox.length], ['503 ledger_unavailable', '403 forbidden', '401 unauthorized', 't|t|0', 0], 'without acknowledgement refused; not for an Editor or an outsider');
  accept = false; eq([brief(await ask(S_ADMIN, { backup_outage: 'acknowledged' })), brief(await ask(S_ADMIN, { backup_outage: 'acknowledged' }, { ...staffDeps, notice: erasureNotice(null, null) })), untouched(), files.objects.has(`${R}/${a.path}`)], ['503 notice_unavailable', '503 notice_unavailable', 't|t|0', true], 'store AND email unavailable: refused, nothing changed');
  let auto: unknown; try { auto = await eraseApplication({ ...eraseDeps, notice }, a.id, 'retention', null); } catch { auto = 'threw'; } eq([auto, untouched()], [{ ok: false, code: 'ledger_unavailable' }, 't|t|0'], 'an automatic erasure never takes this path');
  accept = true; const forced = await ask(S_ADMIN, { backup_outage: 'acknowledged' }), body = 'file' in forced ? {} : forced.body;
  eq([brief(forced), body['complete'], body['backup_record'], body['notice'], body['application'], body['candidate'], untouched(), files.objects.has(`${R}/${a.path}`)], ['200 ok', false, 'pending', 'sent', 'anonymized', 'anonymized', 'f|f|1', false], 'erased in the live systems; answered as NOT complete');
  const m = mailbox[0]!;
  eq([mailbox.length, m.to, m.text.includes(a.id), /lost\.a|Fictional|Applicant|\+52/.test(m.subject + m.text + m.html), parseNotices(m.text).map((e) => `${e.application_id}|${e.candidate_id}|${e.scope}|${e.reason}`), JSON.stringify(parseNotices(m.html.replace(/<[^>]+>/g, '\n')))  === JSON.stringify(parseNotices(m.text))],
    [1, 'team@example.invalid', true, false, [`${a.id}|${a.candidate}|anonymized|data_request`], true], 'one notice to the team mailbox: identifiers only, readable from text and from HTML');
  eq(['file' in forced ? '' : brief(await ask(S_ADMIN, { backup_outage: 'acknowledged' })), mailbox.length], ['200 ok', 1], 'repeating the request sends no second notice');
  // ---- visible while pending
  const view = async (session: string, deps = d): Promise<Record<string, unknown>> => { const r = await staff(session, { action: 'erasure_records' }, deps); return 'file' in r ? {} : { status: r.status, ...r.body }; };
  const during = await view(S_ADMIN); eq([during['status'], during['store'], during['basis'], (during['pending'] as Array<{ application_id: string | null }>).filter((p) => p.application_id === a.id).length, (during['pending'] as unknown[]).length, JSON.stringify(during).includes(a.candidate)],
    [200, 'unavailable', 'last_backup', 1, 2, false], 'store down: the erasures since the last completed backup run are listed as unconfirmed (application and person), without the person id');
  eq([(await view(S_EDITOR))['status'], (await view(S_OUT))['status']], [403, 401], 'Admin only');
  eq(await runDue(maint()).then((r) => (r['erasure_records'] as { state: string }).state), 'unavailable', 'a maintenance trigger during the outage: tried, reported, nothing lost');
  // ---- total loss of the database DURING the outage: only the export of the day and the mailbox remain
  vault.down = false; const alone = new Vault(); for (const [k, v] of vault.objects) alone.objects.set(k, v);   // the store as it is when it answers again: no record of this erasure
  eq([alone.objects.has(recordKey({ application_id: a.id, candidate_id: null, scope: 'anonymized' })!), personal(exported, 'lost.a@example.invalid')], [false, true], 'the store does not know the erasure; the export still holds the person');
  const naive = await recoveryLedger(alone, BACKUP_KEY, exported, 'none_received'); eq(personal(scrubExport(exported, naive.erasures, naive).export, 'lost.a@example.invalid'), true, 'PROOF OF THE RISK: a recovery told "no notice" would bring the person back');
  const notices = parseNotices(mailbox.map((x) => `Subject: ${x.subject}\n> ${x.text.replace(/(.{60})/g, '$1\n> ')}`).join('\n\n-----\n'));   // as pasted from a mail program: quoted and wrapped
  const ledger = await recoveryLedger(alone, BACKUP_KEY, exported, notices), clean = scrubExport(exported, ledger.erasures, ledger).export;
  const cand = clean.tables['careers_candidates']!.find((c) => c['id'] === a.candidate)!;
  eq([ledger.emergency, recoveryProblems(exported, ledger), personal(clean, 'lost.a@example.invalid'), personal(clean, 'lost.keep@example.invalid'), cand['email'], cand['anonymized_at'] !== null, exportProblems(clean), clean.tables['careers_erasure_log']!.some((e) => e['application_id'] === a.id)],
    [{ declared: 'supplied', notices: 1, added: 1 }, [], false, true, null, true, [], true], 'with the notice: the person stays erased, the other applicant is restored, the restored ledger knows the erasure');
  const { emergency: _e, ...unstated } = ledger; let none = ''; try { await recoveryLedger(alone, BACKUP_KEY, exported, undefined as never); none = 'ACCEPTED'; } catch (x) { none = x instanceof LedgerIncomplete ? 'refused' : 'error'; }
  eq([none, recoveryProblems(exported, unstated).length > 0, recoveryProblems(exported, { ...ledger, format: 'sync-careers-ledger/1' }).length > 0, recoveryProblems(exported, { ...ledger, emergency: { declared: 'none_received', notices: 1, added: 0 } }).length > 0], ['refused', true, true, true], 'no statement, an old ledger file, a contradictory statement: refused');
  const bad = (t: string) => { try { parseNotices(t); return 'ACCEPTED'; } catch { return 'refused'; } };
  eq([bad(m.text.replace(':END', '')), bad(m.text.replace('anonymized', 'anonymised')), bad(m.text.replace(`v1:${a.id}`, `v1:${a.id.slice(0, 30)}`)), bad(`ERASURE-NOTICE-v1:none:none:full:manual:${Date.now()}:END`), parseNotices('no notice here').length, parseNotices(`${m.text}\n${m.text}`).length], ['refused', 'refused', 'refused', 'refused', 0, 1], 'a damaged or empty notice stops the recovery; a duplicate counts once');
  eq(noticeLine({ application_id: null, candidate_id: a.candidate, scope: 'full', reason: 'manual', erased_at: new Date(0).toISOString() }), `ERASURE-NOTICE-v1:none:${a.candidate}:full:manual:0000000000000:END`, 'format');
  // The recovery tool: no ledger without the statement; with the notices file the person is erased in the load script.
  const dir = `/tmp/p6-outage-${randomUUID()}`, bucket = `${dir}/store`; await Bun.$`mkdir -p ${bucket}/db ${bucket}/erasure/a ${bucket}/erasure/c`.quiet();
  for (const [k, v] of alone.objects) if (k.startsWith('erasure/') || k === exportName(day)) await Bun.write(`${bucket}/${k}`, v);
  await Bun.write(`${dir}/export.json`, JSON.stringify(exported)); await Bun.write(`${dir}/notices.txt`, mailbox.map((x) => x.text).join('\n')); await Bun.write(`${dir}/damaged.txt`, m.text.replace(':END', ''));
  const tool = (...args: string[]) => { const r = Bun.spawnSync(['bun', 'scripts/careers/backup-tool.ts', ...args], { env: { ...process.env, CAREERS_BACKUP_KEY: BACKUP_KEY, CAREERS_RECOVERY_DRILL_DIR: bucket } }); return { code: r.exitCode, out: r.stdout.toString() + r.stderr.toString() }; };
  const missing = tool('ledger', `${dir}/export.json`, `${dir}/l0.json`), damaged = tool('ledger', `${dir}/export.json`, `${dir}/l1.json`, `${dir}/damaged.txt`), absent = tool('ledger', `${dir}/export.json`, `${dir}/l2.json`, `${dir}/nothing.txt`), empty = (await Bun.write(`${dir}/empty.txt`, 'no notice'), tool('ledger', `${dir}/export.json`, `${dir}/l3.json`, `${dir}/empty.txt`));
  eq([missing.code, damaged.code, absent.code, empty.code, [missing, damaged, absent, empty].every((r) => /RECOVERY MUST NOT CONTINUE/.test(r.out)), (await Promise.all(['l0', 'l1', 'l2', 'l3'].map((f) => Bun.file(`${dir}/${f}.json`).exists()))).includes(true)], [1, 1, 1, 1, true, false], 'tool: no statement, a damaged notice, an unreadable file, a file without notices: no ledger file');
  const okL = tool('ledger', `${dir}/export.json`, `${dir}/ledger.json`, `${dir}/notices.txt`);
  eq([okL.code, /1 emergency notices given, 1 not yet in the store/.test(okL.out), tool('scrub', `${dir}/export.json`, `${dir}/ledger.json`, `${dir}/clean.json`).code, tool('sql', `${dir}/clean.json`, `${dir}/load.sql`, `${dir}/enable.sql`).code, (await Bun.file(`${dir}/load.sql`).text()).includes('lost.a@example.invalid'), (await Bun.file(`${dir}/load.sql`).text()).includes('lost.keep@example.invalid')], [0, true, 0, 0, false, true], 'tool: with the notices the load script no longer holds the erased person');
  await Bun.$`rm -rf ${dir}`.quiet();
  // ---- the store answers again (database intact): the next maintenance trigger writes the records, not the next daily backup
  logs.length = 0; const due = await runDue(maint()); const rec = due['erasure_records'] as { state: string; written: number };
  eq([rec, Object.keys(due).includes('cv_backup'), vault.objects.has(recordKey({ application_id: a.id, candidate_id: null, scope: 'anonymized' })!), vault.objects.has(recordKey({ application_id: null, candidate_id: a.candidate, scope: 'full' })!), logs.some((l) => l.event === 'erasure_records_completed' && l.fields?.['by'] === 'trigger')],
    [{ state: 'written', written: 2 }, false, true, true, true], 'both records written by the trigger, while no backup run was due');
  const late = JSON.parse(new TextDecoder().decode((await unseal(BACKUP_KEY, recordKey({ application_id: a.id, candidate_id: null, scope: 'anonymized' })!, vault.objects.get(recordKey({ application_id: a.id, candidate_id: null, scope: 'anonymized' })!)!))!)) as Record<string, string>;
  eq([typeof late['written_late_at'], Date.parse(late['written_late_at']!) >= Date.parse(late['erased_at']!), late['reason']], ['string', true, 'data_request'], 'the record itself shows that it was written after its erasure (audit)');
  const after = await view(S_ADMIN); eq([after['store'], after['basis'], (after['pending'] as unknown[]).length, 'erasure_records' in (await runDue(maint())), (await reconcileErasureRecords(maint())).state], ['available', 'store', 0, false, 'complete'], 'nothing pending any more; later triggers have nothing to write');
  eq([(await erasureRecordStatus({ db, backup: null })).store, (await operatorTask(maint(), 'erasure_records'))?.['ok'], (await operatorTask(maint({ backup: null }), 'erasure_records'))?.['ok']], ['unavailable', true, false], 'operator report: complete only when the store confirms it');
  eq(vault.objects.has(copyKey(a.doc)), true, 'the CV copy in the store is still there: the erasure is not complete yet');
  const again = await ask(S_ADMIN, {}), b2 = 'file' in again ? {} : again.body; eq([b2['application'], b2['backup_record'], b2['backup_pending'], b2['complete'], vault.objects.has(copyKey(a.doc)), mailbox.length], ['already', 'earlier', 0, true, false, 1], 'repeating the request now removes the copy and answers complete (the daily backup run would have removed it as well)');
  const full = await recoveryLedger(vault, BACKUP_KEY, await readExport({ db }), notices); eq([full.emergency.added, (await verifyBackups(maint())).failed, await ledgerProblems({ db })], [0, 0, []], 'a notice whose record is in the store adds nothing; weekly check clean');
});

const failed = results.filter((r) => !r[1]);
for (const [name, ok, detail] of results) console.log(`${ok ? 'PASS' : 'FAIL'}  ${name}${ok ? '' : `\n      ${detail}`}`);
console.log(`\n${results.length - failed.length} of ${results.length} passed`);
process.exit(failed.length ? 1 : 0);
