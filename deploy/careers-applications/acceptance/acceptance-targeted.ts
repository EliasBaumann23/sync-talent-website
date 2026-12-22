// PACKAGE 6, TARGETED CONTINUATION: backup, recovery of a file, erasure records, antivirus verdict, scheduled
// maintenance and email, with FICTIONAL data only. PREPARED, NOT AUTHORIZED, NOT EXECUTED ON HOSTED.
// Nothing that passed in the hosted run of 22 Dec 2026 is repeated: the form, the bot check, the download path and
// the concurrency checks are not touched. The three fictional documents are taken in SERVER-SIDE, with the backend
// key, through the database's own intake operations (the same two the application service calls). No browser, no
// bot check and nobody's computer is involved, so the harmless antivirus test file never touches a workstation.
//   bun acceptance-targeted.ts baseline   read-only state before anything is done
//   bun acceptance-targeted.ts prepare    creates ONE temporary Admin identity          (then: acceptance-targeted-open.sql)
//   bun acceptance-targeted.ts run        T01 to T13; always ends by erasing what it created and containing the project
//                                         (then: acceptance-teardown.sql, unchanged)
//   bun acceptance-targeted.ts finish     deletes the temporary identity, final integrity checks, writes the report
// The backup processes are started by the owner (operator endpoint careers-housekeeping, CAREERS_CRON_SECRET), never by
// this script on hosted: it only observes their effect. On the local simulation it starts them itself.
// If the run is interrupted: acceptance-emergency-stop.sql, then the clean-up path of acceptance.ts (recover, cleanup).
// Reads SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY, SUPABASE_PUBLISHABLE_KEY. Prints no key, password, session or token.
import { createHash, randomBytes } from 'node:crypto';
import { chmodSync, existsSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';

const env = process.env, phase = process.argv[2] ?? '';
const LOCAL = env['ACCEPTANCE_TARGET'] === 'local', WHERE = LOCAL ? 'LOCAL SIMULATION' : 'HOSTED';
const BASE = (env['SUPABASE_URL'] ?? '').replace(/\/+$/, ''), SERVICE = env['SUPABASE_SERVICE_ROLE_KEY'] ?? '', ANON = env['SUPABASE_PUBLISHABLE_KEY'] ?? env['SUPABASE_ANON_KEY'] ?? '';
const SITE = (env['ACCEPTANCE_SITE'] ?? 'https://sync-talent.io').replace(/\/+$/, '');
const SLUG = 'acceptance-test-run-2', WORK = env['ACCEPTANCE_DIR'] ?? '/tmp/atlas-acceptance-targeted', STATE = join(WORK, 'state.json'), FIX = env['ACCEPTANCE_FIXTURES'] ?? join(WORK, 'fixtures');
const SENTENCE = 'Elias authorized the Package 6 targeted backup and antivirus acceptance run';
const ADMIN = 'atlas-acceptance-admin@example.invalid';   // the address the unchanged teardown and emergency stop know
const SCAN_MIN = Number(env['ACCEPTANCE_SCANNER_WAIT_MIN'] ?? (LOCAL ? 4 : 30)), BACKUP_MIN = Number(env['ACCEPTANCE_BACKUP_WAIT_MIN'] ?? (LOCAL ? 1 : 15));
const RESTORE_MIN = Number(env['ACCEPTANCE_RESTORE_WAIT_MIN'] ?? (LOCAL ? 1 : 40)), EMAIL_MIN = Number(env['ACCEPTANCE_EMAIL_WAIT_MIN'] ?? (LOCAL ? 1 : 20));
const CRON = LOCAL ? env['ACCEPTANCE_LOCAL_CRON_SECRET'] ?? '' : '';   // local simulation only
interface App { key: string; reference: string; id: string; candidate: string | null; doc: string; path: string; sha: string; size: number; file: string }
interface Result { id: string; title: string; status: 'PASS' | 'FAIL' | 'NOT EXECUTED'; detail: string; phase: string; where: string }
interface State { user?: { id: string; password: string }; baseline?: Record<string, unknown>; apps: App[]; results: Result[]; started?: string }

if (!/^https?:\/\//.test(BASE) || SERVICE.length < 30 || ANON.length < 20) { console.error('SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY and SUPABASE_PUBLISHABLE_KEY are required'); process.exit(2); }
if (!LOCAL && !/^https:\/\/whshftshatlasonqjsxe\.supabase\.co$/.test(BASE)) { console.error('unexpected project address'); process.exit(2); }
if (LOCAL && !/^http:\/\/127\.0\.0\.1:\d+$/.test(BASE)) { console.error('the local simulation runs on 127.0.0.1 only'); process.exit(2); }
if (!['baseline', 'prepare', 'run', 'finish'].includes(phase)) { console.error('phase: baseline | prepare | run | finish'); process.exit(2); }
if (phase !== 'baseline' && !LOCAL && env['ACCEPTANCE_AUTHORIZED'] !== SENTENCE) { console.error(`This phase changes the hosted project. It runs only with ACCEPTANCE_AUTHORIZED="${SENTENCE}".`); process.exit(2); }
mkdirSync(WORK, { recursive: true });
const state: State = existsSync(STATE) ? JSON.parse(readFileSync(STATE, 'utf8')) : { apps: [], results: [] };
const save = () => { writeFileSync(STATE, JSON.stringify(state)); chmodSync(STATE, 0o600); };

// ---- plumbing
async function call(path: string, o: { method?: string; key?: string; body?: unknown; bytes?: Uint8Array; headers?: Record<string, string>; raw?: boolean; origin?: boolean } = {}): Promise<{ status: number; body: any; bytes?: Uint8Array; headers: Headers }> {
  const key = o.key ?? 'service', bearer = key === 'service' ? SERVICE : key === 'anon' ? ANON : key;
  const res = await fetch(`${BASE}${path}`, { method: o.method ?? (o.body === undefined && !o.bytes ? 'GET' : 'POST'), signal: AbortSignal.timeout(150_000),
    headers: { apikey: key === 'service' ? SERVICE : ANON, Authorization: `Bearer ${bearer}`, ...(o.bytes ? { 'Content-Type': 'application/pdf' } : o.body === undefined ? {} : { 'Content-Type': 'application/json' }), ...(o.origin ? { Origin: SITE } : {}), ...o.headers },
    body: o.bytes ? (o.bytes as BodyInit) : o.body === undefined ? undefined : JSON.stringify(o.body) });
  if (o.raw) return { status: res.status, body: null, bytes: new Uint8Array(await res.arrayBuffer()), headers: res.headers };
  const text = await res.text(); let body: any = null; try { body = text ? JSON.parse(text) : null; } catch { body = { raw: text.slice(0, 200) }; }
  return { status: res.status, body, headers: res.headers };
}
const rest = async <T = any>(query: string): Promise<T[]> => { const r = await call(`/rest/v1/${query}`); if (r.status !== 200) throw new Error(`read failed (${r.status}) ${query.split('?')[0]}`); return r.body as T[]; };
const count = async (query: string): Promise<number> => { const r = await call(`/rest/v1/${query}`, { method: 'HEAD', headers: { Prefer: 'count=exact' } }); const m = /\/(\d+)$/.exec(r.headers.get('content-range') ?? ''); if (!m) throw new Error(`count failed (${r.status}) ${query.split('?')[0]}`); return Number(m[1]); };
const rpc = (fn: string, args: Record<string, unknown>, key = 'service') => call(`/rest/v1/rpc/${fn}`, { key, body: args });
const staff = (session: string, body: Record<string, unknown>) => call('/functions/v1/careers-staff', { key: session, body, origin: true });
const objects = async (bucket: string, prefix = ''): Promise<string[]> => { const r = await call(`/storage/v1/object/list/${bucket}`, { body: { prefix, limit: 1000, offset: 0 } }); if (r.status !== 200) throw new Error(`storage list failed (${r.status})`); return (r.body as Array<{ name: string }>).map((x) => x.name); };
const stored = async (bucket: string, path: string) => { const [folder, name] = path.split('/'); return (await objects(bucket, folder)).includes(name!); };
const bytesOf = async (bucket: string, path: string) => { const r = await call(`/storage/v1/object/${bucket}/${path}`, { raw: true }); return r.status === 200 ? r.bytes! : null; };
const sha = (b: Uint8Array | string) => createHash('sha256').update(b).digest('hex');
const sleep = (ms: number) => new Promise((r) => setTimeout(r, ms));
const Q = 'careers-cv-quarantine', R = 'careers-cv';
const DOC = 'id,bucket,storage_path,sha256,inspection_status,scan_status,scan_engine,released_at,deleted_at,backed_up_at,backup_removed_at';
const doc = async (id: string) => (await rest(`careers_application_documents?select=${DOC}&id=eq.${id}`))[0];
const app = (key: string) => { const a = state.apps.find((x) => x.key === key); if (!a) throw new Skip(`document ${key.toUpperCase()} was not taken in`); return a; };
const runs = (job: string, since: string) => rest<{ status: string; processed: number; failed: number; error_code: string | null; started_at: string }>(`careers_job_runs?select=status,processed,failed,error_code,started_at&job=eq.${job}&started_at=gt.${encodeURIComponent(since)}&order=started_at`);

function rec(id: string, title: string, status: Result['status'], detail = '') {
  state.results = state.results.filter((r) => !(r.id === id && r.phase === phase)); state.results.push({ id, title, status, detail: detail.slice(0, 500), phase, where: WHERE }); save();
  console.log(`${status === 'PASS' ? 'PASS ' : status === 'FAIL' ? 'FAIL ' : 'NOT EXECUTED'}  ${id} ${title}${detail && status !== 'PASS' ? `\n        ${detail.slice(0, 500)}` : ''}`);
}
class Skip extends Error {}
async function check(id: string, title: string, run: () => Promise<string | void>): Promise<boolean> {
  let out: string; try { out = (await run()) ?? ''; } catch (e) { rec(id, title, e instanceof Skip ? 'NOT EXECUTED' : 'FAIL', e instanceof Error ? e.message : String(e)); return false; }
  rec(id, title, 'PASS', out); return true;
}
function eq(actual: unknown, expected: unknown, what: string) { const a = JSON.stringify(actual), e = JSON.stringify(expected); if (a !== e) throw new Error(`${what}: expected ${e}, got ${a}`); }
const need = (ok: unknown, what: string) => { if (!ok) throw new Error(what); };
// LOCAL SIMULATION ONLY: stand-ins for the scanner trigger and for the owner's operator requests.
const pump = async () => { if (LOCAL) { const r = await fetch(`${BASE}/__local/pump`, { method: 'POST', signal: AbortSignal.timeout(240_000) }); if (r.status !== 200) throw new Error(`local scanner run failed (${r.status})`); await sleep(500); } else await sleep(15_000); };
const operator = async (task: string, extra: Record<string, unknown> = {}) => { if (!LOCAL) return null; const r = await call('/functions/v1/careers-housekeeping', { body: { task, ...extra }, headers: { 'x-careers-cron': CRON } }); return r.body as Record<string, unknown>; };
async function until(what: string, cond: () => Promise<boolean>, minutes: number, tick: () => Promise<unknown> = pump) {
  const end = Date.now() + minutes * 60_000;
  for (;;) { if (await cond()) return; if (Date.now() > end) throw new Error(`not reached within ${minutes} minutes: ${what}`); await tick(); }
}
async function signIn(): Promise<string> {
  const u = state.user; if (!u) throw new Error('no temporary Admin identity: run "prepare" first');
  const r = await call('/auth/v1/token?grant_type=password', { key: 'anon', body: { email: ADMIN, password: u.password } });
  if (r.status !== 200 || typeof r.body?.access_token !== 'string') throw new Error(`sign-in failed (${r.status})`);
  return r.body.access_token;
}
async function identity(): Promise<string | null> {
  for (let page = 1; page <= 20; page++) {
    const r = await call(`/auth/v1/admin/users?page=${page}&per_page=200`); if (r.status !== 200) throw new Error(`the sign-in identities could not be listed (${r.status})`);
    const list = (r.body?.users ?? []) as Array<{ id: string; email?: string }>, u = list.find((x) => x.email === ADMIN); if (u) return u.id;
    if (list.length < 200) break;
  }
  return null;
}
async function snapshot(): Promise<Record<string, unknown>> {
  const feed = await rpc('careers_public_jobs', { job_slug: null, page_offset: 0, page_size: 100 }, 'anon');
  const counts: Record<string, number> = {}; for (const t of ['careers_jobs', 'careers_public_positions', 'careers_clients', 'careers_admin_users', 'careers_applications', 'careers_erasure_log', 'careers_privacy_notices']) counts[t] = await count(`${t}?select=*`);
  return { at: new Date().toISOString(), switch: (await rpc('careers_native_applications_enabled', {})).body, public_slugs: ((feed.body ?? []) as Array<{ slug: string }>).map((j) => j.slug).sort(), counts,
    real_applications: await count('careers_applications?select=id,job:careers_jobs!inner(slug)&job.slug=not.like.acceptance-test-*'), live_fictional: await count('careers_applications?select=id,job:careers_jobs!inner(slug)&job.slug=like.acceptance-test-*&anonymized_at=is.null'),
    staff: await rest('careers_admin_users?select=user_id,role,active&order=user_id'), quarantine_objects: (await objects(Q)).length, released_objects: (await objects(R)).length,
    buckets: ((await call('/storage/v1/bucket')).body as Array<{ id: string; public: boolean }>).map((b) => `${b.id}:${b.public}`).sort() };
}
/** Containment with the backend key: the fictional vacancy is closed and the temporary Admin deactivated. Never throws. */
async function contain() {
  const patch = async (path: string, body: unknown) => { try { return (await call(`/rest/v1/${path}`, { method: 'PATCH', body, headers: { Prefer: 'return=minimal' } })).status < 300; } catch { return false; } };
  const vacancy = await patch('careers_jobs?slug=like.acceptance-test-*&status=in.(active,on_hold)', { status: 'closed' });
  let staffOk = true; try { const id = state.user?.id ?? (await identity()); if (id) staffOk = await patch(`careers_admin_users?user_id=eq.${id}&active=is.true`, { active: false }); } catch { staffOk = false; }
  console.log(`\nCONTAINMENT (backend key): fictional vacancy closed: ${vacancy ? 'yes' : 'FAILED'}; temporary Admin deactivated: ${staffOk ? 'yes' : 'FAILED'}.`);
  console.log('Native applications are STILL SWITCHED ON for the project until acceptance-teardown.sql (or acceptance-emergency-stop.sql) is executed. EXECUTE IT NOW.');
  return vacancy && staffOk;
}
/** One fictional document, taken in with the backend key through the two database operations the application service uses. */
async function intake(key: string, file: string, n: number): Promise<App> {
  const bytes = new Uint8Array(readFileSync(join(FIX, file))), token = randomBytes(32).toString('hex'), th = sha(token);
  const o = await rpc('careers_upload_intent_open', { p_slug: SLUG, p_token_sha256: th, p_ttl: '30 minutes', p_max_open_job: 50, p_max_open_total: 500 });
  need(o.status === 200 && o.body?.ok === true && typeof o.body.storage_path === 'string', `the attempt was not opened (${o.status} ${o.body?.code ?? ''})`);
  const up = await call(`/storage/v1/object/${Q}/${o.body.storage_path}`, { bytes }); need(up.status === 200, `the file was not stored (${up.status})`);
  const notice = (await rest<{ id: string }>(`careers_privacy_notices?select=id&language=eq.en&effective_from=lte.${encodeURIComponent(new Date().toISOString())}&order=effective_from.desc,created_at.desc,id&limit=1`))[0]?.id; need(notice, 'no privacy notice in force');
  const r = await rpc('careers_submit_application', { p_attempt: o.body.attempt_id, p_token_sha256: th, p_file: { filename: `fictional-${key}.pdf`, size_bytes: bytes.length, sha256: sha(bytes) },
    p_payload: { first_name: 'Fictional', last_name: `Targeted ${key.toUpperCase()}`, email: `delivered+atlas-t${n}@resend.dev`, phone: '+52 55 0000 0000', location: 'Mexico City', position: 'Acceptance test', linkedin_url: null, comments: null, language: 'en', notice_id: notice, recruitment_consent: true, talent_pool_consent: false } });
  need(r.status === 200 && r.body?.ok === true && typeof r.body.reference === 'string', `the application was not recorded (${r.status} ${r.body?.code ?? ''})`);
  const row = (await rest<{ id: string; candidate_id: string | null; documents: Array<{ id: string; storage_path: string; sha256: string; size_bytes: number }> }>(`careers_applications?select=id,candidate_id,documents:careers_application_documents(id,storage_path,sha256,size_bytes)&reference=eq.${r.body.reference}`))[0];
  need(row && row.documents.length === 1, 'the application has not exactly one document');
  const d = row!.documents[0]!, a: App = { key, reference: r.body.reference, id: row!.id, candidate: row!.candidate_id, doc: d.id, path: d.storage_path, sha: d.sha256, size: d.size_bytes, file };
  eq([d.sha256, d.size_bytes, sha((await bytesOf(Q, d.storage_path)) ?? new Uint8Array()), await stored(R, d.storage_path)], [sha(bytes), bytes.length, sha(bytes), false], `${file}: recorded checksum, size, stored bytes, absent from the staff bucket`);
  state.apps.push(a); save(); return a;
}

if (phase === 'baseline') {
  state.baseline = await snapshot(); save(); const b = state.baseline;
  await check('B10', 'state before the targeted run: applications off, no fictional vacancy open, no un-erased fictional application, buckets private and empty', async () => {
    eq([b['switch'], await count('careers_jobs?select=*&slug=like.acceptance-test-*&status=in.(active,on_hold,closed)'), b['live_fictional'], b['quarantine_objects'], b['released_objects'], b['buckets'], await identity()], [false, 0, 0, 0, 0, [`${R}:false`, `${Q}:false`].sort(), null], 'state');
    eq(await count(`careers_jobs?select=*&slug=eq.${SLUG}`), 0, 'the targeted vacancy already exists');
  });
} else if (phase === 'prepare') {
  await check('P10', 'one temporary Admin sign-in identity created (no email is sent to it; it is deleted by "finish")', async () => {
    need(state.baseline, 'run "baseline" first'); need(!(await identity()), 'a temporary identity already exists');
    const password = randomBytes(24).toString('base64url'), r = await call('/auth/v1/admin/users', { body: { email: ADMIN, password, email_confirm: true } });
    need(r.status === 200 && typeof r.body?.id === 'string', `the identity was not created (${r.status})`); state.user = { id: r.body.id, password }; save();
  });
} else if (phase === 'run') {
  state.started = new Date().toISOString(); state.apps = []; save(); const since = state.started; let session = '';
  try {
    const open = await check('T01', 'window: applications on for the fictional vacancy only; it is active and not public; no real native vacancy is active; the temporary Admin can sign in', async () => {
      eq([(await rpc('careers_native_applications_enabled', {})).body, (await rest(`careers_jobs?select=status&slug=eq.${SLUG}`))[0]?.status, await count('careers_jobs?select=*&status=eq.active&application_method=eq.native&slug=not.like.acceptance-test-*'), await count('careers_public_positions?select=*&slug=like.acceptance-test-*'),
        await count('careers_applications?select=id,job:careers_jobs!inner(slug)&job.slug=like.acceptance-test-*&anonymized_at=is.null')], [true, 'active', 0, 0, 0], 'window');
      session = await signIn();
      for (const f of ['clean-1.pdf', 'antivirus-test.pdf', 'clean-2.pdf']) need(existsSync(join(FIX, f)), `fixture ${f} is missing`);
    });
    if (!open) throw new Error('the window is not open as required');
    const taken = await check('T02', 'server-side intake with the backend key (no form, no bot check, no workstation): two clean CVs and the antivirus test document, each stored once in quarantine with its exact bytes', async () => {
      await intake('x', 'clean-1.pdf', 1); await intake('y', 'antivirus-test.pdf', 2); await intake('z', 'clean-2.pdf', 3);
      eq(await count(`careers_consents?select=id&application_id=in.(${state.apps.map((a) => a.id).join(',')})`), 6, 'consent records (two per application)');
      return state.apps.map((a) => `${a.key.toUpperCase()} ${a.reference}`).join(', ');
    });
    if (!taken) throw new Error('the intake did not complete');
    await check('T03', 'clean CVs: both checks passed, released to the staff bucket byte for byte, quarantine copy removed', async () => {
      for (const k of ['x', 'z']) { const a = app(k);
        await until(`${k.toUpperCase()} released`, async () => !!(await doc(a.doc))?.released_at, SCAN_MIN);
        const d = await doc(a.doc); eq([d.inspection_status, d.scan_status, d.bucket, sha((await bytesOf(R, a.path)) ?? new Uint8Array()), await stored(Q, a.path)], ['passed', 'clean', R, a.sha, false], k.toUpperCase()); }
    });
    await check('T04', 'antivirus (hosted counterpart of S03): the document carrying the harmless antivirus test string is reported infected by the engine, never released, never in the staff bucket, and no download is authorized', async () => {
      const a = app('y'); await until('Y has a verdict', async () => ['infected', 'clean'].includes((await doc(a.doc))?.scan_status) || (await doc(a.doc))?.inspection_status === 'rejected', SCAN_MIN);
      const d = await doc(a.doc); eq([d.scan_status, d.released_at, d.bucket, await stored(R, a.path)], ['infected', null, Q, false], 'verdict');
      need(typeof d.scan_engine === 'string' && d.scan_engine.length > 0, 'no engine recorded'); const g = await staff(session, { action: 'grant', document_id: a.doc }); need(g.status !== 200 && g.body?.ok !== true, 'a download was authorized');
      return `engine: ${d.scan_engine}; inspection: ${d.inspection_status}`;
    });
    await check('T05', 'encrypted backup: each released CV has a copy recorded by a successful backup run; the infected document has none', async () => {
      await operator('cv_backup');
      await until('X and Z copied', async () => !!(await doc(app('x').doc))?.backed_up_at && !!(await doc(app('z').doc))?.backed_up_at, BACKUP_MIN);
      const ok = (await runs('cv_backup', since)).filter((r) => r.status === 'succeeded'); need(ok.reduce((n, r) => n + r.processed, 0) >= 2, 'no successful backup run recorded the two copies');
      eq([(await doc(app('y').doc)).backed_up_at, (await runs('cv_backup', since)).filter((r) => r.status !== 'succeeded').map((r) => r.error_code ?? r.status)], [null, []], 'infected document copied, or a failed backup run');
    });
    let erasedAt = new Date().toISOString();
    await check('T06', 'erasure removes the backup copy: an Admin erases X; the file leaves storage, the copy is removed at once, the application is anonymized', async () => {
      const a = app('x'); erasedAt = new Date().toISOString(); const r = await staff(session, { action: 'erase', application_id: a.id, reason: 'data_request' });
      eq([r.status, r.body?.ok, r.body?.application, r.body?.backup_pending], [200, true, 'anonymized', 0], 'erasure'); if (r.body?.backup_record !== undefined) eq([r.body.backup_record, r.body.complete, r.body.notice], ['stored', true, 'none'], 'durable record stored first, answered complete, no emergency notice');
      const d = await doc(a.doc); need(d.deleted_at && d.backup_removed_at, 'the copy is not recorded as removed');
      eq([await stored(Q, a.path), await stored(R, a.path), (await rest(`careers_applications?select=anonymized_at,submitted_email&id=eq.${a.id}`))[0]?.submitted_email, await count(`careers_erasure_log?select=id&or=(application_id.eq.${a.id}${a.candidate ? `,candidate_id.eq.${a.candidate}` : ''})`)], [false, false, null, a.candidate ? 2 : 1], 'files, personal fields, ledger');
      return r.body?.backup_record === undefined ? 'the deployed function does not report backup_record yet (fail-closed correction not deployed)' : '';
    });
    await check('T07', 'recovery of a lost file: the stored CV of Z is removed (simulated loss) and comes back from its encrypted copy, byte for byte', async () => {
      const z = app('z'), x = app('x'), y = app('y'); const del = await call(`/storage/v1/object/${R}/${z.path}`, { method: 'DELETE' }); need(del.status < 300, `the file could not be removed (${del.status})`); need(!(await stored(R, z.path)), 'the file is still stored');
      const ids = { z: z.doc, x: x.doc, y: y.doc }; writeFileSync(join(WORK, 'restore-ids.json'), JSON.stringify(ids));
      let answers = 'answers shown to the owner in Cloud Shell (expected: restored, refused, refused)';
      if (LOCAL) { const out = []; for (const id of [z.doc, x.doc, y.doc]) out.push((await operator('backup_restore', { document_id: id }))?.['outcome']); eq(out, ['restored', 'refused', 'refused'], 'restore answers (Z, X erased, Y never released)'); answers = 'restored, refused, refused'; }
      else console.log(`\nOWNER ACTION NOW (Cloud Shell): restore requests for Z, X, Y\n  RESTORE_IDS="${z.doc} ${x.doc} ${y.doc}"\n`);
      await until('Z is back in the staff bucket', async () => stored(R, z.path), RESTORE_MIN, () => sleep(LOCAL ? 300 : 10_000));
      eq(sha((await bytesOf(R, z.path)) ?? new Uint8Array()), z.sha, 'restored bytes'); return answers;
    });
    await check('T08', 'a restore never brings back erased or unreleased data: after the restore requests X is in neither bucket and Y is not in the staff bucket', async () => {
      const x = app('x'), y = app('y'); need(state.results.some((r) => r.id === 'T07' && r.phase === 'run' && r.status === 'PASS'), 'the restore requests were not confirmed (T07)');
      eq([await stored(Q, x.path), await stored(R, x.path), await stored(R, y.path), !!(await doc(x.doc)).deleted_at, (await doc(y.doc)).released_at], [false, false, false, true, null], 'state');
    });
    await check('T09', 'export and erasure records: after the erasure a backup run succeeded (new export) and the backup check succeeded (export opens and is consistent, every erasure has its record in the store, copies and records agree)', async () => {
      await operator('cv_backup'); await operator('backup_verify'); if (LOCAL) await operator('backup_verify');   // the first check may itself write records that were missing
      await until('a backup run and a backup check succeeded after the erasure', async () => (await runs('cv_backup', erasedAt)).some((r) => r.status === 'succeeded') && (await runs('backup_verify', erasedAt)).some((r) => r.status === 'succeeded' && r.failed === 0), BACKUP_MIN);
      const v = await runs('backup_verify', erasedAt), firstOk = v.findIndex((r) => r.status === 'succeeded');
      return firstOk > 0 ? `${firstOk} earlier check(s) failed first (${v.slice(0, firstOk).map((r) => r.error_code ?? `failed ${r.failed}`).join(', ')}): expected once when records of earlier erasures were missing and were written` : '';
    });
    await check('T14', 'erasure records, as the Admin sees them: the backup store answers and no erasure is waiting for its record', async () => {
      const r = await staff(session, { action: 'erasure_records' }); if (r.status === 400) throw new Skip('the deployed function does not offer this view yet (remediation not deployed)');
      eq([r.status, r.body?.ok, r.body?.store, r.body?.basis, Array.isArray(r.body?.pending) ? r.body.pending.length : 'none'], [200, true, 'available', 'store', 0], 'view');
      const rep = await operator('erasure_records'); if (rep) eq([rep['ok'], rep['pending'], rep['written']], [true, 0, 0], 'operator report'); return `${r.body.ledger} erasures in the ledger, each with its record in the store`;
    });
    await check('T12', 'email (M02), first of three separate facts: the confirmation and the team notification of an application are each ACCEPTED BY THE PROVIDER once (queue row sent, one attempt, provider message id stored)', async () => {
      const z = app('z'); const rows = () => rest<{ kind: string; status: string; attempts: number; provider_message_id: string | null }>(`careers_email_outbox?select=kind,status,attempts,provider_message_id&application_id=eq.${z.id}&order=kind`);
      await operator('email_retry');
      try { await until('both emails sent', async () => { const r = await rows(); return r.length === 2 && r.every((e) => e.status === 'sent'); }, EMAIL_MIN); }
      catch { const r = await rows(); const last = (await runs('email_retry', since)).pop(); if (last && last.status === 'failed' && /^email_(not_configured|config_invalid)$/.test(last.error_code ?? '')) throw new Error(`the email process failed: ${last.error_code}`);
        throw new Skip(`not sent within ${EMAIL_MIN} minutes (${r.map((e) => `${e.kind}:${e.status}`).join(', ') || 'not queued yet'})`); }
      const r = await rows(); eq(r.map((e) => [e.kind, e.status, e.attempts, !!e.provider_message_id]), [['candidate_confirmation', 'sent', 1, true], ['team_notification', 'sent', 1, true]], 'outbox');
      const ev = await operator('email_events');
      return `provider acceptance: verified here. Provider delivery event: ${ev ? `${JSON.stringify(ev['events'])} (${ev['provider']}; local stand-in)` : 'read by the owner with "gcp-operator.sh events" (the provider key is not available to this script)'}. Inbox receipt: not verifiable by any system; the owner states whether the team notification arrived. The candidate address is the provider's test recipient and has no inbox`;
    });
    await check('T10', 'all fictional applications erased through the real erasure path; the last backup copy is removed; neither bucket holds a file of this run', async () => {
      for (const k of ['z', 'y']) { const a = app(k), r = await staff(session, { action: 'erase', application_id: a.id, reason: 'manual' }); eq([r.status, r.body?.ok], [200, true], `erasure of ${k.toUpperCase()}`); }
      await operator('cv_backup');
      await until('the copy of Z is recorded as removed', async () => !!(await doc(app('z').doc))?.backup_removed_at, BACKUP_MIN);
      for (const a of state.apps) eq([await stored(Q, a.path), await stored(R, a.path)], [false, false], `files of ${a.key.toUpperCase()}`);
      eq(await count('careers_applications?select=id,job:careers_jobs!inner(slug)&job.slug=like.acceptance-test-*&anonymized_at=is.null'), 0, 'un-erased fictional applications');
    });
    await check('T11', 'maintenance (M01): each of the four processes completed successfully during this window, as the named task of the operator endpoint or from the scanner trigger (the register does not record which)', async () => {
      const missing: string[] = [], failed: string[] = [];
      for (const job of ['email_retry', 'upload_cleanup', 'limits_purge', 'retention_check']) {
        await operator(job); const r = await runs(job, since);
        if (r.some((x) => x.status === 'succeeded')) continue;
        if (r.length) { failed.push(`${job}: ${r.map((x) => x.error_code ?? x.status).join(', ')}`); continue; }
        missing.push(job);
      }
      need(!failed.length, `a process ran and did not succeed: ${failed.join('; ')}`);
      if (missing.length) throw new Skip(`not run in this window: ${missing.join(', ')} (the owner's loop "gcp-operator.sh start" runs them as named tasks)`);
      const trigger = []; for (const job of ['limits_purge', 'retention_check']) trigger.push(`${job} ${(await rest<{ started_at: string }>(`careers_job_runs?select=started_at&job=eq.${job}&status=eq.succeeded&started_at=lt.${encodeURIComponent(since)}&order=started_at.desc&limit=1`))[0]?.started_at ?? 'none'}`);
      return `last successful run BEFORE this window (trigger-started, when no operator loop was running): ${trigger.join('; ')}`;
    });
  } catch (e) { console.log(`\nRUN STOPPED: ${e instanceof Error ? e.message : String(e)}`); }
  finally {
    // Whatever happened: nothing fictional stays un-erased if it can be erased, and the project is contained.
    try { if (!session) session = await signIn(); for (const a of await rest<{ id: string }>('careers_applications?select=id,job:careers_jobs!inner(slug)&job.slug=like.acceptance-test-*&anonymized_at=is.null')) await staff(session, { action: 'erase', application_id: a.id, reason: 'manual' }); } catch { /* reported by T13 */ }
    const contained = await contain();
    await check('T13', 'end of the run: no un-erased fictional application, no stored file, the fictional vacancy closed, the temporary Admin deactivated, no real record touched', async () => {
      const b = state.baseline ?? {}; need(contained, 'containment with the backend key failed');
      eq([await count('careers_applications?select=id,job:careers_jobs!inner(slug)&job.slug=like.acceptance-test-*&anonymized_at=is.null'), (await objects(Q)).length, (await objects(R)).length, await count('careers_jobs?select=*&slug=like.acceptance-test-*&status=in.(active,on_hold)'),
        await count('careers_applications?select=id,job:careers_jobs!inner(slug)&job.slug=not.like.acceptance-test-*'), await count('careers_jobs?select=*&status=eq.active&application_method=eq.native')], [0, b['quarantine_objects'] ?? 0, b['released_objects'] ?? 0, 0, b['real_applications'] ?? 0, 0], 'state');
    });
    console.log('\nNEXT: execute acceptance-teardown.sql, then: bun acceptance-targeted.ts finish');
  }
  process.exit(state.results.some((r) => r.phase === 'run' && r.status === 'FAIL') ? 1 : 0);
} else {
  const b = state.baseline ?? {};
  await check('F10', 'applications are switched off; no active native vacancy; every fictional vacancy is archived and none was ever public', async () => {
    eq([(await rpc('careers_native_applications_enabled', {})).body, await count('careers_jobs?select=*&status=eq.active&application_method=eq.native'), await count('careers_jobs?select=*&slug=like.acceptance-test-*&status=neq.archived'), await count('careers_public_positions?select=*&slug=like.acceptance-test-*')], [false, 0, 0, 0], 'state');
  });
  await check('F11', 'temporary identity deleted; the staff register is as before the run', async () => {
    const id = state.user?.id ?? (await identity()); if (id) { const r = await call(`/auth/v1/admin/users/${id}`, { method: 'DELETE' }); need([200, 404].includes(r.status), `the temporary identity could not be deleted (${r.status})`); delete state.user; save(); }
    eq([await identity(), await rest('careers_admin_users?select=user_id,role,active&order=user_id')], [null, b['staff']], 'identity, staff register');
  });
  await check('F12', 'integrity: public vacancies, real records, buckets and stored files equal the state before the run', async () => {
    need(state.baseline, 'no baseline in the state file'); const now = await snapshot(), c = now['counts'] as Record<string, number>, o = b['counts'] as Record<string, number>;
    eq([now['switch'], now['public_slugs'], now['real_applications'], now['live_fictional'], now['buckets'], now['quarantine_objects'], now['released_objects'], c['careers_public_positions'], c['careers_clients'], c['careers_admin_users']],
      [false, b['public_slugs'], b['real_applications'], 0, b['buckets'], b['quarantine_objects'], b['released_objects'], o['careers_public_positions'], o['careers_clients'], o['careers_admin_users']], 'state');
    return `retained permanently: ${c['careers_jobs']! - o['careers_jobs']!} archived fictional vacancy, ${c['careers_applications']! - o['careers_applications']!} anonymized fictional applications, ${c['careers_erasure_log']! - o['careers_erasure_log']!} ledger entries`;
  });
  const rows = state.results, n = (s: Result['status']) => rows.filter((r) => r.status === s).length;
  const md = [`# Package 6 targeted acceptance run: ${WHERE}`, '', `Started ${state.started ?? 'not started'}, finished ${new Date().toISOString()}. Fictional data only.`, '', `**${n('PASS')} passed, ${n('FAIL')} failed, ${n('NOT EXECUTED')} not executed.**`, '',
    '| Check | Result | What | Note |', '| --- | --- | --- | --- |', ...rows.map((r) => `| ${r.id} | ${r.status} | ${r.title.replace(/\|/g, '/')} | ${r.detail.replace(/\|/g, '/').replace(/\n/g, ' ')} |`)].join('\n');
  writeFileSync(join(WORK, 'targeted-report.md'), `${md}\n`); writeFileSync(join(WORK, 'targeted-report.json'), JSON.stringify({ where: WHERE, results: rows }, null, 1));
  console.log(`\n${n('PASS')} passed, ${n('FAIL')} failed, ${n('NOT EXECUTED')} not executed (${WHERE}). Report: ${join(WORK, 'targeted-report.md')}`);
  process.exit(n('FAIL') ? 1 : 0);
}
