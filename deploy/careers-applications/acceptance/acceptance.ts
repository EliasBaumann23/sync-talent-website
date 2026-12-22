// PACKAGE 6: the hosted acceptance run of candidate applications, with FICTIONAL data only.
//   bun acceptance.ts baseline     read-only: state of the project before anything is done (may be run at any time)
//   bun acceptance.ts prepare      creates the three temporary sign-in identities            (then: acceptance-setup.sql)
//   bun acceptance.ts run          every test, the erasure of all fictional applications     (then: acceptance-teardown.sql)
//   bun acceptance.ts finish       deletes the temporary identities, final integrity checks, writes the report
// When anything fails or is interrupted (containment is separate from clean-up):
//   bun acceptance.ts contain      closes the fictional vacancy and deactivates the temporary staff with the backend key.
//                                  "run" does this by itself when it ends, fails or is interrupted. It cannot switch
//                                  native applications off: that is acceptance-emergency-stop.sql, which needs nothing from this script.
//   bun acceptance.ts contained    checks that the project is contained and that nothing can be submitted
//   bun acceptance.ts resume       continuation after the work folder was lost: ACCEPTANCE_CHECKPOINT=<saved checkpoint> restores the
//                                  baseline and earlier results and renews the temporary passwords (contained run, no application)
//   bun acceptance.ts cleanup      after acceptance-recover.sql: erases every fictional application (then teardown, finish)
// ACCEPTANCE_BY_HAND=1 with "run": the bot check refuses an automated browser, so a person submits the five fictional
// documents on the acceptance page as an Admin and the run takes each application over by the checksum of its file
// (waits ACCEPTANCE_BY_HAND_FIRST_MIN for the first, then ACCEPTANCE_BY_HAND_NEXT_MIN for the others; a document that
// does not arrive is reported NOT EXECUTED). After a contained run without applications: acceptance-reopen.sql first.
// "prepare", "run" and "finish" change the hosted project and refuse to start unless ACCEPTANCE_AUTHORIZED carries the
// sentence below, which is set only after Elias authorized the Package 6 run. The same script runs unchanged against
// the local simulation (ACCEPTANCE_TARGET=local): there the sign-in service, storage, Google identity, bot check,
// email and backup are stand-ins, so the report marks every result with the environment it was obtained in.
// Reads: SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY, SUPABASE_PUBLISHABLE_KEY from the environment. Prints no key,
// password, session, ticket or link. Temporary passwords live in the state file (mode 600) and are deleted by "finish".
import { createHash, randomBytes } from 'node:crypto';
import { chmodSync, existsSync, mkdirSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';

const env = process.env, HERE = import.meta.dir, phase = process.argv[2] ?? '';
const LOCAL = env['ACCEPTANCE_TARGET'] === 'local', WHERE = LOCAL ? 'LOCAL SIMULATION' : 'HOSTED';
const BASE = (env['SUPABASE_URL'] ?? '').replace(/\/+$/, ''), SERVICE = env['SUPABASE_SERVICE_ROLE_KEY'] ?? '', ANON = env['SUPABASE_PUBLISHABLE_KEY'] ?? env['SUPABASE_ANON_KEY'] ?? '';
const SITE = (env['ACCEPTANCE_SITE'] ?? 'https://sync-talent.io').replace(/\/+$/, '');   // the allowed origin that serves the acceptance page
const SLUG = 'acceptance-test-run-1', WORK = env['ACCEPTANCE_DIR'] ?? '/tmp/atlas-acceptance', STATE = join(WORK, 'state.json'), FIX = join(WORK, 'fixtures');
const SENTENCE = 'Elias authorized the Package 6 hosted acceptance run';
const WAIT_MIN = Number(env['ACCEPTANCE_SCANNER_WAIT_MIN'] ?? (LOCAL ? 4 : 45));
const PEOPLE = { admin: 'atlas-acceptance-admin@example.invalid', editor: 'atlas-acceptance-editor@example.invalid', outsider: 'atlas-acceptance-outsider@example.invalid' } as const;
type Who = keyof typeof PEOPLE;
interface App { key: string; reference: string; id: string; doc: string; path: string; sha: string; size: number; file: string; note?: string }
interface State { users: Partial<Record<Who, { id: string; password: string }>>; baseline?: Record<string, unknown>; apps: App[]; results: Result[]; started?: string }
interface Result { id: string; title: string; status: 'PASS' | 'FAIL' | 'NOT EXECUTED'; detail: string; phase: string; where: string }

if (!/^https?:\/\//.test(BASE) || SERVICE.length < 30 || ANON.length < 20) { console.error('SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY and SUPABASE_PUBLISHABLE_KEY are required'); process.exit(2); }
if (!LOCAL && !/^https:\/\/whshftshatlasonqjsxe\.supabase\.co$/.test(BASE)) { console.error('unexpected project address'); process.exit(2); }
if (LOCAL && !/^http:\/\/127\.0\.0\.1:\d+$/.test(BASE)) { console.error('the local simulation runs on 127.0.0.1 only'); process.exit(2); }
if (['prepare', 'resume', 'run', 'cleanup', 'finish'].includes(phase) && !LOCAL && env['ACCEPTANCE_AUTHORIZED'] !== SENTENCE) { console.error(`This phase changes the hosted project. It runs only with ACCEPTANCE_AUTHORIZED="${SENTENCE}".`); process.exit(2); }
mkdirSync(WORK, { recursive: true });
const state: State = existsSync(STATE) ? JSON.parse(readFileSync(STATE, 'utf8')) : { users: {}, apps: [], results: [] };
const save = () => { writeFileSync(STATE, JSON.stringify(state)); chmodSync(STATE, 0o600); };

// ---- plumbing
type Key = 'service' | 'anon' | string;   // or a session
async function call(path: string, o: { method?: string; key?: Key; body?: unknown; headers?: Record<string, string>; raw?: boolean; origin?: boolean } = {}): Promise<{ status: number; body: any; bytes?: Uint8Array; headers: Headers }> {
  const key = o.key ?? 'service', bearer = key === 'service' ? SERVICE : key === 'anon' ? ANON : key;
  const res = await fetch(`${BASE}${path}`, { method: o.method ?? (o.body === undefined ? 'GET' : 'POST'), signal: AbortSignal.timeout(150_000),
    headers: { apikey: key === 'service' ? SERVICE : ANON, Authorization: `Bearer ${bearer}`, ...(o.body === undefined ? {} : { 'Content-Type': 'application/json' }), ...(o.origin ? { Origin: SITE } : {}), ...o.headers },
    body: o.body === undefined ? undefined : JSON.stringify(o.body) });
  if (o.raw || (res.headers.get('content-type') ?? '').startsWith('application/pdf')) return { status: res.status, body: null, bytes: new Uint8Array(await res.arrayBuffer()), headers: res.headers };
  const text = await res.text(); let body: any = null; try { body = text ? JSON.parse(text) : null; } catch { body = { raw: text.slice(0, 200) }; }
  return { status: res.status, body, headers: res.headers };
}
const rest = async <T = any>(query: string, key: Key = 'service'): Promise<T[]> => { const r = await call(`/rest/v1/${query}`, { key }); if (r.status !== 200) throw new Error(`read failed (${r.status}) ${query.split('?')[0]}`); return r.body as T[]; };
const count = async (query: string, key: Key = 'service'): Promise<number> => { const r = await call(`/rest/v1/${query}`, { key, method: 'HEAD', headers: { Prefer: 'count=exact' } }); const m = /\/(\d+)$/.exec(r.headers.get('content-range') ?? ''); if (!m) throw new Error(`count failed (${r.status}) ${query.split('?')[0]}`); return Number(m[1]); };
const rpc = (fn: string, args: Record<string, unknown>, key: Key = 'service') => call(`/rest/v1/rpc/${fn}`, { key, body: args });
const apply = (body: Record<string, unknown>) => call('/functions/v1/careers-apply', { key: 'anon', body, origin: true });
const staff = (session: string | null, body: Record<string, unknown>) => call('/functions/v1/careers-staff', { key: session ?? 'anon', body, origin: true });
const objects = async (bucket: string, prefix = ''): Promise<string[]> => { const r = await call(`/storage/v1/object/list/${bucket}`, { body: { prefix, limit: 1000, offset: 0 } }); if (r.status !== 200) throw new Error(`storage list failed (${r.status})`); return (r.body as Array<{ name: string }>).map((x) => x.name); };
const stored = async (bucket: string, path: string) => { const [folder, name] = path.split('/'); return (await objects(bucket, folder)).includes(name!); };
const sha = (b: Uint8Array) => createHash('sha256').update(b).digest('hex');
const sleep = (ms: number) => new Promise((r) => setTimeout(r, ms));
const DOC = 'id,application_id,bucket,storage_path,sha256,size_bytes,inspection_status,scan_status,released_at,deleted_at,scan_attempts,scan_locked_until,backed_up_at,original_filename';
const doc = async (id: string) => (await rest(`careers_application_documents?select=${DOC}&id=eq.${id}`))[0];
const TEST_JOBS = `job:careers_jobs!inner(slug)&job.slug=like.acceptance-test-*`;

function rec(id: string, title: string, status: Result['status'], detail = '') {
  state.results = state.results.filter((r) => !(r.id === id && r.phase === phase)); state.results.push({ id, title, status, detail: detail.slice(0, 400), phase, where: WHERE }); save();
  console.log(`${status === 'PASS' ? 'PASS ' : status === 'FAIL' ? 'FAIL ' : 'NOT EXECUTED'}  ${id} ${title}${detail && status !== 'PASS' ? `\n        ${detail.slice(0, 400)}` : ''}`);
  // LOCAL SIMULATION ONLY: interruption tests. "kill" ends the process at once, as a crash or a closed terminal would; "fail" raises an error.
  if (LOCAL && env['ACCEPTANCE_ABORT_AFTER'] === id) { if (env['ACCEPTANCE_ABORT_MODE'] === 'fail') throw new Fatal(`simulated failure after ${id}`); console.log(`SIMULATED CRASH after ${id}`); process.exit(97); }
}
class Fatal extends Error {}
class Skip extends Error {}
async function check(id: string, title: string, run: () => Promise<string | void>) {
  let out: string; try { out = (await run()) ?? ''; } catch (e) { rec(id, title, e instanceof Skip ? 'NOT EXECUTED' : 'FAIL', e instanceof Error ? e.message : String(e)); return; }
  rec(id, title, 'PASS', out);
}
function eq(actual: unknown, expected: unknown, what: string) { const a = JSON.stringify(actual), e = JSON.stringify(expected); if (a !== e) throw new Error(`${what}: expected ${e}, got ${a}`); }
const need = (ok: unknown, what: string) => { if (!ok) throw new Error(what); };

async function signIn(who: Who): Promise<string> {
  const u = state.users[who]; if (!u) throw new Error(`no temporary identity for ${who}`);
  const r = await call('/auth/v1/token?grant_type=password', { key: 'anon', body: { email: PEOPLE[who], password: u.password } });
  if (r.status !== 200 || typeof r.body?.access_token !== 'string') throw new Error(`sign-in failed for ${who} (${r.status})`);
  return r.body.access_token;
}
async function snapshot(): Promise<Record<string, unknown>> {
  const feed = await rpc('careers_public_jobs', { job_slug: null, page_offset: 0, page_size: 100 }, 'anon');
  const tables = ['careers_jobs', 'careers_job_events', 'careers_public_positions', 'careers_clients', 'careers_admin_users', 'careers_candidates', 'careers_applications', 'careers_application_documents', 'careers_consents', 'careers_privacy_notices', 'careers_erasure_log', 'careers_email_outbox'];
  const counts: Record<string, number> = {}; for (const t of tables) counts[t] = await count(`${t}?select=*`);
  return { at: new Date().toISOString(), switch: (await rpc('careers_native_applications_enabled', {})).body, public_slugs: ((feed.body ?? []) as Array<{ slug: string }>).map((j) => j.slug).sort(), counts,
    real_applications: await count(`careers_applications?select=id,job:careers_jobs!inner(slug)&job.slug=not.like.acceptance-test-*`), staff: (await rest('careers_admin_users?select=user_id,role,active&order=user_id')),
    quarantine_objects: (await objects('careers-cv-quarantine')).length, released_objects: (await objects('careers-cv')).length,
    buckets: ((await call('/storage/v1/bucket')).body as Array<{ id: string; public: boolean }>).map((b) => `${b.id}:${b.public}`).sort() };
}
const pump = async () => { if (LOCAL) { const r = await fetch(`${BASE}/__local/pump`, { method: 'POST', signal: AbortSignal.timeout(240_000) }); if (r.status !== 200) throw new Error(`local scanner run failed (${r.status})`); await sleep(1000); } else await sleep(20_000); };
async function until(what: string, cond: () => Promise<boolean>, minutes = WAIT_MIN) {
  const end = Date.now() + minutes * 60_000;
  for (;;) { if (await cond()) return; if (Date.now() > end) throw new Error(`not reached within ${minutes} minutes: ${what}`); await pump(); }
}
const BY_HAND = env['ACCEPTANCE_BY_HAND'] === '1', HAND_FIRST = Number(env['ACCEPTANCE_BY_HAND_FIRST_MIN'] ?? 40) * 60_000, HAND_NEXT = Number(env['ACCEPTANCE_BY_HAND_NEXT_MIN'] ?? 10) * 60_000;
let handSince = 0;
// The application a person submitted with this exact file (found by its checksum), checked like an automated one.
// When the scanner already handled the document, "in quarantine only" can no longer be observed: its end state is checked instead.
async function byHand(key: string, file: string): Promise<App> {
  const bytes = new Uint8Array(readFileSync(join(FIX, file))), end = handSince ? Math.max(Date.now() + 15_000, handSince + HAND_NEXT) : Date.now() + HAND_FIRST;
  console.log(`WAITING  ${key.toUpperCase()}: ${file}, to be submitted by hand on ${SITE}/admin/acceptance/${SLUG}`);
  let a: any, d: any;
  for (;;) {
    for (const x of await rest(`careers_application_documents?select=${DOC}&sha256=eq.${sha(bytes)}&deleted_at=is.null`)) {
      if (state.apps.some((y) => y.doc === x.id)) continue;
      const hit = (await rest(`careers_applications?select=id,reference,status,source,submitted_email,${TEST_JOBS}&id=eq.${x.application_id}`))[0];
      if (hit) { a = hit; d = x; break; }
    }
    if (a) break; if (Date.now() > end) throw new Skip(`${file} was not submitted by hand within the waiting time`); await sleep(3000);
  }
  handSince ||= Date.now();
  need(a.source === 'web_form' && a.status === 'new', 'the hand-submitted application is not a new web-form application');
  need(LOCAL || /@resend\.dev$/.test(a.submitted_email), 'a hand-submitted application does not use the mail provider\'s test address');
  need(d.size_bytes === bytes.length, 'the stored document is not the uploaded file');
  let note = 'submitted by hand';
  if (d.inspection_status === 'pending' && !d.released_at) {
    need(d.bucket === 'careers-cv-quarantine' && await stored('careers-cv-quarantine', d.storage_path), 'the file is not in the quarantine bucket');
    need(!(await stored('careers-cv', d.storage_path)), 'the file is in the staff bucket before any check');
  } else if (d.released_at) {
    need(d.inspection_status === 'passed' && d.scan_status === 'clean', 'released without both checks passed');
    need(await stored('careers-cv', d.storage_path) && !(await stored('careers-cv-quarantine', d.storage_path)), 'a released file is not in the staff bucket only');
    note += '; the scanner had already released it when it was read, so "in quarantine only" was not observed';
  } else {
    need(!(await stored('careers-cv', d.storage_path)), 'an unreleased file is in the staff bucket');
    note += '; the scanner had already handled it when it was read (not released), so "in quarantine only" was not observed';
  }
  const app: App = { key, reference: a.reference, id: a.id, doc: d.id, path: d.storage_path, sha: d.sha256, size: d.size_bytes, file, note };
  state.apps = state.apps.filter((x) => x.key !== key); state.apps.push(app); save(); return app;
}
async function browser(key: string, file: string, future: boolean): Promise<App> {
  if (BY_HAND) return byHand(key, file);
  // Hosted: the mail provider's own test address (it accepts the message and delivers nowhere; an invented domain would be refused or bounce).
  const pdf = join(FIX, file), bytes = new Uint8Array(readFileSync(pdf)), mail = LOCAL ? `atlas.acceptance.${key}.${randomBytes(3).toString('hex')}@example.invalid` : `delivered+atlas-${key}-${randomBytes(3).toString('hex')}@resend.dev`;
  const p = Bun.spawnSync(['python3', join(HERE, 'acceptance_browser.py')], { env: { ...env, ACC_SITE: SITE, ACC_EMAIL: PEOPLE.admin, ACC_PASSWORD: state.users.admin!.password, ACC_SLUG: SLUG, ACC_PDF: pdf, ACC_FIRST: 'Fictional', ACC_LAST: `Acceptance ${key.toUpperCase()}`,
    ACC_CANDIDATE_EMAIL: mail, ACC_FUTURE: future ? '1' : '0', ACC_SCREENSHOT: join(WORK, `confirmation-${key}.png`) }, stderr: 'pipe' });
  const line = p.stdout.toString().trim().split('\n').pop() ?? ''; let out: any = {}; try { out = JSON.parse(line); } catch { /* reported below */ }
  if (!out.ok) throw new Error(`browser: ${out.stage ?? 'no result'} ${out.message ?? p.stderr.toString().slice(-200)} ${out.page ? `| page: ${String(out.page).slice(0, 200)}` : ''}`);
  const a = (await rest(`careers_applications?select=id,reference,status,source,submitted_email,${TEST_JOBS}&reference=eq.${out.reference}`))[0];
  need(a && a.submitted_email === mail && a.source === 'web_form' && a.status === 'new', 'the application shown in the browser is not the one stored');
  const d = (await rest(`careers_application_documents?select=${DOC}&application_id=eq.${a.id}`))[0];
  need(d && d.sha256 === sha(bytes) && d.size_bytes === bytes.length && d.bucket === 'careers-cv-quarantine' && !d.released_at, 'the stored document is not the uploaded file in quarantine');
  need(await stored('careers-cv-quarantine', d.storage_path), 'the file is not in the quarantine bucket');
  need(!(await stored('careers-cv', d.storage_path)), 'the file is in the staff bucket before any check');
  const app: App = { key, reference: a.reference, id: a.id, doc: d.id, path: d.storage_path, sha: d.sha256, size: d.size_bytes, file };
  state.apps = state.apps.filter((x) => x.key !== key); state.apps.push(app); save(); return app;
}
const app = (key: string) => { const a = state.apps.find((x) => x.key === key); if (!a) throw new Skip(`application ${key.toUpperCase()} was not submitted`); return a; };

// The temporary identities, found by address when the state file is gone.
async function identities(): Promise<Partial<Record<Who, string>>> {
  const out: Partial<Record<Who, string>> = {};
  for (let page = 1; page <= 20; page++) {
    const r = await call(`/auth/v1/admin/users?page=${page}&per_page=200`); if (r.status !== 200) throw new Error(`the sign-in identities could not be listed (${r.status})`);
    const list = (r.body?.users ?? []) as Array<{ id: string; email?: string }>;
    for (const who of Object.keys(PEOPLE) as Who[]) { const u = list.find((x) => x.email === PEOPLE[who]); if (u) out[who] = u.id; }
    if (list.length < 200) break;
  }
  return out;
}
/** In-band containment with the backend key: the fictional vacancy is closed and the temporary staff deactivated. Never throws. */
async function contain(): Promise<{ vacancy: boolean; staff: boolean }> {
  const patch = async (path: string, body: unknown) => { try { const r = await call(`/rest/v1/${path}`, { method: 'PATCH', body, headers: { Prefer: 'return=minimal' } }); return r.status < 300; } catch { return false; } };
  const vacancy = await patch('careers_jobs?slug=like.acceptance-test-*&status=in.(active,on_hold)', { status: 'closed' });
  let staffOk = true;
  try { const ids = Object.values({ ...(await identities()), ...Object.fromEntries(Object.entries(state.users).map(([k, v]) => [k, v!.id])) }); if (ids.length) staffOk = await patch(`careers_admin_users?user_id=in.(${ids.join(',')})&active=is.true`, { active: false }); } catch { staffOk = false; }
  console.log(`\nCONTAINMENT (backend key): fictional vacancy closed: ${vacancy ? 'yes' : 'FAILED'}; temporary staff deactivated: ${staffOk ? 'yes' : 'FAILED'}.`);
  console.log('Native applications are STILL SWITCHED ON for the project until acceptance-emergency-stop.sql (or acceptance-teardown.sql) is executed. EXECUTE IT NOW.');
  return { vacancy, staff: staffOk };
}
// The acceptance window stays fictional-only: no real native vacancy active, no real application received.
async function windowIntact(base: Record<string, unknown>) {
  eq([await count('careers_jobs?select=*&status=eq.active&application_method=eq.native&slug=not.like.acceptance-test-*'), await count(`careers_applications?select=id,job:careers_jobs!inner(slug)&job.slug=not.like.acceptance-test-*`),
    await count('careers_public_positions?select=*&slug=like.acceptance-test-*')], [0, base['real_applications'], 0], 'real native vacancies active, real applications, fictional vacancies public');
}

// ---- phases
if (phase === 'baseline') {
  const s = await snapshot(); console.log(JSON.stringify(s, null, 1));
  // ACCEPTANCE_SNAPSHOT_ONLY=1: reads only (the endpoint check below counts one request in the rate-limit table).
  if (env['ACCEPTANCE_SNAPSHOT_ONLY'] !== '1') await check('B01', 'functions answer; nothing is open without the right caller', async () => {
    eq([(await apply({ action: 'context', slug: SLUG, language: 'en' })).body?.accepting, (await staff(null, { action: 'grant', document_id: '00000000-0000-4000-8000-000000000000' })).status,
      (await call('/functions/v1/careers-scanner', { key: 'anon', body: { action: 'poll' } })).status, (await call('/functions/v1/careers-housekeeping', { key: 'anon', body: { task: 'due' } })).status], [false, 401, 404, 404], 'answers');
  });
} else if (phase === 'prepare') {
  need(!Object.keys(state.users).length, 'temporary identities already exist in the state file: run "finish" first'); state.started = new Date().toISOString();
  state.baseline = await snapshot(); save();
  need(state.baseline['switch'] === false, 'native applications are not switched off');
  for (const who of Object.keys(PEOPLE) as Who[]) {
    const password = randomBytes(24).toString('base64url');
    const r = await call('/auth/v1/admin/users', { body: { email: PEOPLE[who], password, email_confirm: true } });
    if (r.status !== 200 || typeof r.body?.id !== 'string') throw new Error(`the temporary identity for ${who} could not be created (${r.status})`);
    state.users[who] = { id: r.body.id, password }; save();
  }
  rec('P01', 'three temporary sign-in identities created (no email is sent to them; they are deleted by "finish")', 'PASS');
  console.log('\nNEXT: execute acceptance-setup.sql, then: bun acceptance.ts run');
} else if (phase === 'resume') {
  // Continuation on another day: the work folder did not survive, so the temporary passwords and the baseline are gone.
  // Restores the baseline and the earlier results from the saved checkpoint (it holds no password) and gives the three
  // temporary identities new passwords. Only while the run is contained and no fictional application exists.
  need(!Object.keys(state.users).length, 'the state file still holds the temporary identities: nothing to resume, continue with acceptance-reopen.sql');
  const file = env['ACCEPTANCE_CHECKPOINT'] ?? ''; need(file !== '' && existsSync(file), 'ACCEPTANCE_CHECKPOINT must name the saved checkpoint file');
  const cp = JSON.parse(readFileSync(file, 'utf8')) as { started?: string; baseline?: Record<string, unknown>; results?: Result[]; identities?: Partial<Record<Who, string>> };
  need(!!cp.baseline && Array.isArray(cp.results) && !!cp.identities, 'the checkpoint is incomplete (baseline, results, identities)');
  need((await rpc('careers_native_applications_enabled', {})).body === false && (await count('careers_jobs?select=*&slug=like.acceptance-test-*&status=in.(active,on_hold)')) === 0, 'not contained: execute acceptance-emergency-stop.sql first');
  need((await count(`careers_applications?select=id,${TEST_JOBS}`)) === 0, 'fictional applications exist: this is not a run stopped before the first application (acceptance-recover.sql and "cleanup" instead)');
  const ids = await identities();
  for (const who of Object.keys(PEOPLE) as Who[]) need(!!ids[who] && ids[who] === cp.identities![who], `the temporary identity for ${who} is not the one of the checkpoint`);
  for (const who of Object.keys(PEOPLE) as Who[]) {
    const password = randomBytes(24).toString('base64url'), r = await call(`/auth/v1/admin/users/${ids[who]}`, { method: 'PUT', body: { password } });
    if (r.status !== 200) throw new Error(`the temporary password for ${who} could not be renewed (${r.status})`);
    state.users[who] = { id: ids[who]!, password }; save();
  }
  state.baseline = cp.baseline; state.started = cp.started; state.results = cp.results!.filter((r) => r.phase !== 'resume'); save();
  rec('P02', 'continuation: baseline and earlier results restored from the checkpoint; the three temporary identities got new passwords', 'PASS');
  console.log('\nNEXT: execute acceptance-reopen.sql, then: ACCEPTANCE_BY_HAND=1 bun acceptance.ts run');
} else if (phase === 'run') {
  let ended = false;
  const stop = async (why: string) => { if (ended) return; ended = true; console.log(`\nRUN STOPPED: ${why}`); await contain(); process.exit(1); };
  process.on('SIGINT', () => { void stop('interrupted'); }); process.on('SIGTERM', () => { void stop('terminated'); });
  try {
  if (!existsSync(join(FIX, 'clean-1.pdf'))) throw new Error(`fixtures missing: bash make_fixtures.sh ${FIX}`);
  const S = { admin: await signIn('admin'), editor: await signIn('editor'), outsider: await signIn('outsider') };
  const base = state.baseline ?? {};

  await check('V01', 'the fictional vacancy is active and not public: list, direct request, staff-only table, sitemap', async () => {
    const job = (await rest(`careers_jobs?select=status,application_method&slug=eq.${SLUG}`))[0]; eq([job?.status, job?.application_method], ['active', 'native'], 'vacancy');
    const list = (await rpc('careers_public_jobs', { job_slug: null, page_offset: 0, page_size: 100 }, 'anon')).body as Array<{ slug: string }>;
    eq([list.some((j) => j.slug.startsWith('acceptance-test-')), (await rpc('careers_public_jobs', { job_slug: SLUG, page_offset: 0, page_size: 10 }, 'anon')).body, list.map((j) => j.slug).sort()], [false, [], base['public_slugs']], 'public feed');
    eq(await count(`careers_public_positions?select=*&slug=like.acceptance-test-*`), 0, 'public list');
    need((await call(`/rest/v1/careers_jobs?select=slug&slug=eq.${SLUG}`, { key: 'anon' })).status >= 400, 'a visitor can read the vacancy table');
    eq((await rest(`careers_jobs?select=slug&slug=eq.${SLUG}`, S.outsider)).length, 0, 'a signed-in person without a role sees the vacancy');
    if (LOCAL) return 'sitemap and public pages: NOT part of the local simulation';
    for (const path of ['/sitemap.xml', '/careers', `/careers/${SLUG}`]) { const r = await fetch(`${SITE}${path}`, { signal: AbortSignal.timeout(30_000) }); const text = await r.text(); need(!text.includes(SLUG) || (path.endsWith(SLUG) && !text.includes('FICTIONAL Acceptance Test Position')), `${path} mentions the fictional vacancy`); }
  });
  await check('V02', 'applications to it are closed for a visitor, an Editor and a person without a role; open for an Admin only', async () => {
    const ctx = { action: 'context', slug: SLUG, language: 'en' }, look = (r: { body: any }) => `${r.body?.accepting}|${r.body?.reason ?? ''}`;
    eq([look(await apply(ctx)), look(await apply({ ...ctx, acceptance_session: S.editor })), look(await apply({ ...ctx, acceptance_session: S.outsider })), look(await apply({ ...ctx, acceptance_session: 'not-a-session-0000000000' })), look(await apply({ ...ctx, slug: 'no-such-vacancy-0000' }))], Array(5).fill('false|closed'), 'refusals');
    const open = await apply({ ...ctx, acceptance_session: S.admin });
    eq([open.body?.accepting, open.body?.notice?.version, typeof open.body?.turnstile_site_key], [true, 'ACCEPTANCE-TEST-1', 'string'], 'Admin');
    const before = await count('careers_upload_intents?select=*');
    eq([(await apply({ action: 'start', slug: SLUG, turnstile_token: 'x' })).body?.code, (await apply({ action: 'start', slug: SLUG, turnstile_token: 'x', acceptance_session: S.editor })).body?.code], ['closed', 'closed'], 'start refusals');
    eq(await count('careers_upload_intents?select=*'), before, 'an upload attempt was opened');
  });
  await check('V03', 'bot check: an Admin without a valid verification result gets no upload address', async () => {
    const before = await count('careers_upload_intents?select=*');
    const r = await apply({ action: 'start', slug: SLUG, turnstile_token: '', acceptance_session: S.admin });
    eq([r.status, r.body?.code, await count('careers_upload_intents?select=*')], [403, 'bot_check_failed', before], 'refusal');
    return LOCAL ? 'bot check is a stand-in locally' : '';
  });
  await check('V05', 'acceptance window: only fictional applications are possible (no real native vacancy active, none can be activated: checked by the setup script)', async () => { await windowIntact(base); });
  await check('V04', 'no real vacancy accepts applications under the fictional notice', async () => {
    const real = (await rest('careers_jobs?select=slug&status=eq.active&application_method=eq.native&slug=not.like.acceptance-test-*')); eq(real.length, 0, 'active real native vacancies');
    const inForce = (await rest('careers_privacy_notices?select=version,effective_from&language=eq.en&effective_from=lte.now&order=effective_from.desc,created_at.desc&limit=1'))[0];
    if (inForce?.version !== 'ACCEPTANCE-TEST-1') return `a real notice (${inForce?.version}) is in force; the fictional one is dated 2000-01-01`;
  });

  // ---- submissions through the real form in a real browser
  for (const [key, file, future, title] of [['a', 'clean-1.pdf', true, 'clean CV, with consent for future opportunities'], ['b', 'active-content.pdf', false, 'CV with active content (JavaScript)'], ['c', 'antivirus-test.pdf', false, 'CV carrying the harmless antivirus test string']] as const)
    await check(`A0${'abc'.indexOf(key) + 1}`, `browser: ${title} submitted through the form; stored once, in quarantine only, with the uploaded bytes`, async () => { const a = await browser(key, file, future); return a.note ? `${a.reference}: ${a.note}` : LOCAL ? `verification widget is a stand-in locally (${a.reference})` : a.reference; });
  await check('A04', 'consents recorded with the notice version; two emails queued per application; nothing public changed', async () => {
    const a = app('a'), consents = await rest(`careers_consents?select=purpose,action,provenance,notice:careers_privacy_notices(version)&application_id=eq.${a.id}&order=purpose`);
    eq(consents.map((c) => `${c.purpose}:${c.action}:${c.provenance}:${c.notice?.version}`), ['recruitment:granted:web_form:ACCEPTANCE-TEST-1', 'talent_pool:granted:web_form:ACCEPTANCE-TEST-1'], 'consents of A');
    eq((await rest(`careers_consents?select=purpose,action&application_id=eq.${app('b').id}&order=purpose`)).map((c) => `${c.purpose}:${c.action}`), ['recruitment:granted', 'talent_pool:declined'], 'consents of B');
    eq((await rest(`careers_email_outbox?select=kind&application_id=eq.${a.id}&order=kind`)).length, 2, 'queued emails of A');
    eq(await count('careers_public_positions?select=*'), (base['counts'] as Record<string, number>)?.['careers_public_positions'], 'public list');
  });

  await check('G01', 'acceptance window after the submissions: still fictional-only; every queued email belongs to a fictional application', async () => {
    await windowIntact(base);
    eq(await count(`careers_email_outbox?select=id,application:careers_applications!inner(job:careers_jobs!inner(slug))&application.job.slug=not.like.acceptance-test-*&created_at=gte.${state.started}`), 0, 'emails queued for a real application during the window');
  });

  // ---- inspection and scanning by the real scanner
  await check('S01', 'clean CV: both checks passed for the same file, released to the staff bucket byte for byte, quarantine copy removed', async () => {
    const a = app('a'); await until('release of A', async () => !!(await doc(a.doc)).released_at);
    const d = await doc(a.doc); eq([d.inspection_status, d.scan_status, d.bucket, d.sha256], ['passed', 'clean', 'careers-cv', a.sha], 'document');
    eq([await stored('careers-cv', a.path), await stored('careers-cv-quarantine', a.path)], [true, false], 'buckets');
    return `attempts ${d.scan_attempts}`;
  });
  await check('S02', 'active content: rejected by the inspection, never released, kept away from staff; the application itself is not rejected', async () => {
    const b = app('b'); await until('verdict on B', async () => (await doc(b.doc)).inspection_status === 'rejected');
    const d = await doc(b.doc); eq([d.inspection_status, d.released_at, d.bucket, await stored('careers-cv', b.path)], ['rejected', null, 'careers-cv-quarantine', false], 'document');
    eq((await rest(`careers_applications?select=status&id=eq.${b.id}`))[0].status, 'new', 'application status');
    eq((await staff(S.admin, { action: 'grant', document_id: b.doc })).status, 404, 'download authorization for a rejected document');
  });
  await check('S03', 'antivirus test string: reported infected by the engine, never released', async () => {
    const c = app('c'); await until('verdict on C', async () => ['infected'].includes((await doc(c.doc)).scan_status));
    const d = await doc(c.doc); eq([d.scan_status, d.released_at, await stored('careers-cv', c.path)], ['infected', null, false], 'document');
    eq((await staff(S.admin, { action: 'grant', document_id: c.doc })).status, 404, 'download authorization for an infected document');
  });
  await check('S04', 'interrupted release: a recorded pair of results without the release step is completed by the next scanner contact', async () => {
    const d0 = await browser('d', 'clean-2.pdf', false);
    const claimed = await doc(d0.doc); if (claimed.scan_locked_until || claimed.released_at || claimed.inspection_status !== 'pending') throw new Skip('the scanner reached the document before the test could record the pair (hosted timing); covered locally by P12');
    // Recorded by this test with the backend key, exactly as the scanner function records a pair; the file is the clean fixture.
    const r = await rpc('careers_record_document_checks', { p_document: d0.doc, p_sha256: d0.sha, p_inspection: 'passed', p_inspection_engine: 'acceptance-test/recorded-by-the-test', p_scan: 'clean', p_scan_engine: 'acceptance-test/recorded-by-the-test' });
    need(r.status === 200 && r.body?.releasable === true, `the pair was not recorded (${r.status} ${r.body?.code})`);
    eq([(await doc(d0.doc)).released_at, await stored('careers-cv', d0.path)], [null, false], 'released without the release step');
    await until('release of D', async () => !!(await doc(d0.doc)).released_at);
    eq([await stored('careers-cv', d0.path), await stored('careers-cv-quarantine', d0.path)], [true, false], 'buckets');
  });
  await check('S05', 'abandoned lease: a document locked by a worker that never answers is not touched while locked; afterwards one failed attempt is counted, it is retried after its waiting time, and completes', async () => {
    const e0 = await browser('e', 'clean-3.pdf', false);
    const lock = new Date(Date.now() + (LOCAL ? 6_000 : 150_000)).toISOString();
    const r = await call(`/rest/v1/careers_application_documents?id=eq.${e0.doc}&released_at=is.null&scan_locked_until=is.null&inspection_status=eq.pending`, { method: 'PATCH', body: { scan_locked_until: lock }, headers: { Prefer: 'return=representation' } });
    if (r.status !== 200 || (r.body as unknown[]).length !== 1) throw new Skip('the scanner reached the document before the test could lock it (hosted timing); covered locally by P03/P04');
    await pump(); const during = await doc(e0.doc);
    if (Date.parse(lock) > Date.now()) eq([during.released_at, during.inspection_status, during.scan_attempts], [null, 'pending', 0], 'touched while locked');
    await until('the ended lease to be counted', async () => (await doc(e0.doc)).scan_attempts >= 1);
    const counted = await doc(e0.doc); eq([counted.scan_attempts, counted.scan_status, counted.released_at, await stored('careers-cv', e0.path)], [1, 'failed', null, false], 'after the ended lease');
    // The retry waits 15 minutes by design. Hosted: waited for in real time. Local simulation only: the waiting time is ended by hand.
    if (LOCAL) await call(`/rest/v1/careers_application_documents?id=eq.${e0.doc}`, { method: 'PATCH', body: { scan_next_attempt_at: new Date().toISOString() } });
    await until('release of E', async () => !!(await doc(e0.doc)).released_at);
    const done = await doc(e0.doc); eq([done.sha256, done.inspection_status, done.scan_status], [e0.sha, 'passed', 'clean'], 'released document');
    return LOCAL ? 'waiting time ended by hand in the local simulation' : `attempts ${done.scan_attempts}`;
  });
  rec('S06', 'late result after lease expiry is refused; a result needs the ticket of its current lease', 'NOT EXECUTED', 'needs the scanner\'s own Google identity, which this script cannot and must not hold. Executed locally: backend suite P05-P09 (real database).');

  // ---- staff access
  await check('D01', 'CV download: Admin and Editor each get the file byte for byte, once per authorization; both steps are in the history', async () => {
    const a = app('a'), local = new Uint8Array(readFileSync(join(FIX, a.file)));
    for (const who of ['admin', 'editor'] as const) {
      const g = await staff(S[who], { action: 'grant', document_id: a.doc }); need(g.status === 200 && /^[0-9a-f]{64}$/.test(g.body?.token ?? ''), `${who}: authorization refused (${g.status})`);
      const f = await staff(S[who], { action: 'download', token: g.body.token }); need(f.bytes && f.status === 200, `${who}: download refused (${f.status})`);
      eq([sha(f.bytes!), sha(f.bytes!) === sha(local), f.headers.get('content-disposition')], [a.sha, true, `attachment; filename="CV-${a.reference}.pdf"`], `${who}: delivered file`);
      eq((await staff(S[who], { action: 'download', token: g.body.token })).status, 404, `${who}: second use`);
    }
    const ev = (await rest(`careers_application_events?select=event_type,actor_user_id&application_id=eq.${a.id}&event_type=like.cv_download_*`)).map((e) => `${e.event_type}:${e.actor_user_id === state.users.admin!.id ? 'admin' : e.actor_user_id === state.users.editor!.id ? 'editor' : 'other'}`).sort();
    eq(ev, ['cv_download_authorized:admin', 'cv_download_authorized:editor', 'cv_download_started:admin', 'cv_download_started:editor'], 'history');
  });
  await check('D02', 'CV download refused: visitor, person without a role, another staff member\'s authorization, wrong token, quarantined document; no storage address is handed out', async () => {
    const a = app('a'), g = await staff(S.editor, { action: 'grant', document_id: a.doc });
    eq([(await staff(null, { action: 'grant', document_id: a.doc })).status, (await staff(S.outsider, { action: 'grant', document_id: a.doc })).status, (await staff(S.outsider, { action: 'download', token: g.body.token })).status,
      (await staff(S.admin, { action: 'download', token: g.body.token })).status, (await staff(S.editor, { action: 'download', token: 'f'.repeat(64) })).status, (await staff(S.admin, { action: 'grant', document_id: app('b').doc })).status], [401, 401, 401, 404, 404, 404], 'refusals');
    need(!JSON.stringify(g.body).includes(a.path) && !JSON.stringify(g.body).includes('storage'), 'the authorization answer contains a storage address');
    for (const key of ['anon', S.outsider, S.editor]) need((await call(`/storage/v1/object/careers-cv/${a.path}`, { key, raw: true })).status >= 400, 'the staff bucket can be read directly');
    eq((await staff(S.editor, { action: 'download', token: g.body.token })).status, 200, 'the rightful holder afterwards');
  });
  await check('C01', 'concurrency: ten simultaneous uses of one authorization deliver the file exactly once', async () => {
    const g = await staff(S.admin, { action: 'grant', document_id: app('a').doc });
    const many = await Promise.all(Array.from({ length: 10 }, () => staff(S.admin, { action: 'download', token: g.body.token })));
    eq(many.filter((r) => r.status === 200 && r.bytes).length, 1, 'deliveries');
  });
  await check('C02', 'concurrency: two staff members change the same status at the same moment; one change is stored, nothing is overwritten', async () => {
    const e0 = app('e'), change = (key: string, to: string) => call(`/rest/v1/careers_applications?id=eq.${e0.id}&status=eq.new`, { key, method: 'PATCH', body: { status: to }, headers: { Prefer: 'return=representation' } });
    const [x, y] = await Promise.all([change(S.admin, 'in_review'), change(S.editor, 'shortlisted')]);
    eq([x, y].filter((r) => r.status === 200 && (r.body as unknown[]).length === 1).length, 1, 'accepted changes');
    eq((await rest(`careers_application_events?select=id&application_id=eq.${e0.id}&event_type=eq.status_changed`)).length, 1, 'history entries');
  });

  // ---- consent, erasure, retention
  await check('W01', 'withdrawal of the future-opportunities consent: recorded by an Admin with their own session; refused for an Editor', async () => {
    const a = app('a'), row = { application_id: a.id, purpose: 'talent_pool', action: 'withdrawn', notice_id: (await rest(`careers_consents?select=notice_id&application_id=eq.${a.id}&purpose=eq.talent_pool`))[0].notice_id, language: 'en', provenance: 'staff_recorded' };
    need((await call('/rest/v1/careers_consents', { key: S.editor, body: row })).status >= 400, 'an Editor recorded a withdrawal');
    eq((await call('/rest/v1/careers_consents', { key: S.admin, body: row })).status, 201, 'Admin');
    const last = (await rest(`careers_consents?select=action,recorded_by&application_id=eq.${a.id}&purpose=eq.talent_pool&order=recorded_at.desc&limit=1`))[0];
    eq([last.action, last.recorded_by], ['withdrawn', state.users.admin!.id], 'record');
  });
  const erased = async (a: App) => {
    const row = (await rest(`careers_applications?select=anonymized_at,submitted_first_name,submitted_last_name,submitted_email,submitted_phone,submitted_location,submitted_position,comments,candidate_id&id=eq.${a.id}`))[0], d = await doc(a.doc);
    eq([!!row.anonymized_at, row.submitted_first_name, row.submitted_last_name, row.submitted_email, row.submitted_phone, row.submitted_location, row.submitted_position, row.comments], [true, null, null, null, null, null, null, null], `${a.key}: personal fields`);
    eq([!!d.deleted_at, d.original_filename, await stored('careers-cv', a.path), await stored('careers-cv-quarantine', a.path)], [true, '[redacted]', false, false], `${a.key}: document`);
    need((await count(`careers_erasure_log?select=*&application_id=eq.${a.id}&scope=in.(anonymized,full)`)) >= 1, `${a.key}: no ledger entry`);
    eq((await staff(S.admin, { action: 'grant', document_id: a.doc })).status, 404, `${a.key}: download after erasure`);
  };
  await check('E01', 'erasure: refused for an Editor; by an Admin the file leaves storage first, then the application is anonymized; a download authorized earlier is useless', async () => {
    const a = app('a'), g = await staff(S.admin, { action: 'grant', document_id: a.doc });
    eq((await staff(S.editor, { action: 'erase', application_id: a.id, reason: 'data_request' })).status, 403, 'Editor');
    const r = await staff(S.admin, { action: 'erase', application_id: a.id, reason: 'data_request' }); need(r.status === 200 && r.body?.ok, `erasure refused (${r.status} ${r.body?.code})`);
    await erased(a); eq((await staff(S.admin, { action: 'download', token: g.body.token })).status, 404, 'earlier authorization');
    eq((await rest(`careers_email_outbox?select=status&application_id=eq.${a.id}&status=in.(pending,sending)`)).length, 0, 'emails still queued for an erased person');
  });
  await check('E02', 'concurrency: two erasures of one application at the same moment end in one consistent anonymized record', async () => {
    const d0 = app('d'); const rs = await Promise.all([staff(S.admin, { action: 'erase', application_id: d0.id, reason: 'manual' }), staff(S.admin, { action: 'erase', application_id: d0.id, reason: 'manual' })]);
    need(rs.some((r) => r.status === 200) && rs.every((r) => [200, 409].includes(r.status)), `answers ${rs.map((r) => r.status)}`); await erased(d0);
  });
  await check('M01', 'scheduled maintenance ran from the scanner trigger and recorded each process', async () => {
    const runs = await rest(`careers_job_runs?select=job,status&started_at=gte.${state.started ?? new Date(Date.now() - 86_400_000).toISOString()}&order=started_at`);
    const ok = new Set(runs.filter((r) => r.status === 'succeeded').map((r) => r.job)), failed = [...new Set(runs.filter((r) => r.status === 'failed').map((r) => r.job))];
    for (const job of ['email_retry', 'upload_cleanup', 'limits_purge', 'retention_check']) need(ok.has(job), `no successful run of ${job} (runs: ${runs.length})`);
    return `succeeded: ${[...ok].join(', ')}${failed.length ? `; failed at least once: ${failed.join(', ')}` : ''}`;
  });
  await check('M02', 'email: the confirmation and the team notification of an application were sent once each', async () => {
    const rows = await rest(`careers_email_outbox?select=kind,status,attempts,provider_message_id,last_error_code&application_id=eq.${app('b').id}&order=kind`);
    if (rows.every((r) => r.status === 'pending' && r.attempts === 0)) throw new Skip('email is not configured in this project: both emails stay queued and the application is unaffected');
    eq(rows.map((r) => `${r.kind}:${r.status}:${!!r.provider_message_id}`), [...rows.map((r) => `${r.kind}:sent:true`)], 'outbox'); eq(rows.length, 2, 'emails');
    return LOCAL ? 'mail provider is a stand-in locally; real delivery NOT verified' : 'accepted by the provider; arrival in a mailbox is checked by Elias';
  });
  await check('K01', 'backup: an encrypted copy of a released CV exists and the copy of an erased CV is gone', async () => {
    // ACCEPTANCE_BACKUP_WAIT_MIN: time given to an operator-started backup run (careers-housekeeping, task cv_backup) to copy the released CV.
    let e0 = await doc(app('e').doc);
    for (const end = Date.now() + Number(env['ACCEPTANCE_BACKUP_WAIT_MIN'] ?? 0) * 60_000; !e0.backed_up_at && Date.now() < end; e0 = await doc(app('e').doc)) await sleep(10_000);
    const a0 = await rest(`careers_application_documents?select=backed_up_at,backup_removed_at&id=eq.${app('a').doc}`);
    if (!e0.backed_up_at) { const run = (await rest(`careers_job_runs?select=status&job=eq.cv_backup&order=started_at.desc&limit=1`))[0]; throw new Skip(run ? 'no copy yet: the daily backup of this window ran before a CV was released, or the backup store is not configured. Check again after the next daily run' : 'no backup run happened during the test window (it is due once a day)'); }
    if (a0[0].backed_up_at) need(a0[0].backup_removed_at, 'the copy of the erased CV is not recorded as removed');
    return LOCAL ? 'backup store is a stand-in locally; restore drill: backend suite E07/E12' : 'restore drill is a separate owner step (needs the housekeeping secret)';
  });
  rec('R01', 'retention expiry erases an application when its date is reached', 'NOT EXECUTED', 'needs months to pass; the date cannot be set by hand (database rule). Executed locally with a controlled clock: backend suite E05.');

  // ---- every fictional application is erased; no temporary document remains
  await check('Z01', 'all fictional applications erased through the real erasure path; both buckets hold no file of this run', async () => {
    const left = await rest(`careers_applications?select=id,${TEST_JOBS}&anonymized_at=is.null`);
    for (const row of left) { const r = await staff(S.admin, { action: 'erase', application_id: row.id, reason: 'manual' }); need(r.status === 200, `erasure of a fictional application refused (${r.status} ${r.body?.code})`); }
    for (const a of state.apps) await erased(a);
    eq(await count(`careers_applications?select=id,${TEST_JOBS}&anonymized_at=is.null`), 0, 'fictional applications with personal data');
    eq([(await objects('careers-cv-quarantine')).length, (await objects('careers-cv')).length], [base['quarantine_objects'], base['released_objects']], 'stored files compared with the start');
    eq(await count('careers_upload_intents?select=*&consumed_at=is.null&removed_at=is.null'), 0, 'open upload attempts');
  });
  await check('Z02', 'operational figures: the application counters shown to staff do not include any fictional record', async () => {
    eq(await count(`careers_applications?select=id,job:careers_jobs!inner(slug)&job.slug=not.like.acceptance-test-*`), base['real_applications'], 'real applications');
    need((await count(`careers_applications?select=id,${TEST_JOBS}`)) >= state.apps.length, 'fictional applications are missing');
  });
  await check('G02', 'acceptance window at the end of the run: still fictional-only', async () => { await windowIntact(base); });
  } catch (e) { await stop(`error: ${e instanceof Error ? e.message : String(e)}`); }
  // The window is closed as soon as the tests end, whatever their result; the switch itself goes off with the next SQL step.
  ended = true; const c = await contain();
  const open = state.results.some((r) => r.phase === 'run' && r.id === 'Z01' && r.status === 'PASS') && c.vacancy && c.staff;
  console.log(open ? '\nNEXT: execute acceptance-teardown.sql, then: bun acceptance.ts finish' : '\nNOT CLEAN: execute acceptance-emergency-stop.sql NOW. Then: acceptance-recover.sql, bun acceptance.ts cleanup, acceptance-teardown.sql, bun acceptance.ts finish');
  if (!open) process.exit(1);
} else if (phase === 'contain') {
  const c = await contain(); process.exit(c.vacancy && c.staff ? 0 : 1);
} else if (phase === 'contained') {
  // After acceptance-emergency-stop.sql (or teardown part 1). Reads, and requests that must be refused; changes nothing.
  await check('X01', 'contained: native applications off, no fictional vacancy open, no temporary staff member active, no real native vacancy active', async () => {
    const ids = Object.values(await identities());
    eq([(await rpc('careers_native_applications_enabled', {})).body, await count('careers_jobs?select=*&slug=like.acceptance-test-*&status=in.(active,on_hold)'), ids.length ? await count(`careers_admin_users?select=*&user_id=in.(${ids.join(',')})&active=is.true`) : 0,
      await count('careers_jobs?select=*&status=eq.active&application_method=eq.native'), await count('careers_public_positions?select=*&slug=like.acceptance-test-*')], [false, 0, 0, 0, 0], 'state');
  });
  await check('X02', 'contained: nothing can be submitted, by a visitor or with the temporary Admin session; no upload address is issued', async () => {
    const before = await count('careers_upload_intents?select=*'); let admin: string | null = null; try { admin = await signIn('admin'); } catch { /* no identity or no password: the visitor checks below still apply */ }
    const look = (r: { body: any }) => `${r.body?.accepting ?? r.body?.ok}|${r.body?.reason ?? r.body?.code ?? ''}`, ctx = { action: 'context', slug: SLUG, language: 'en' }, start = { action: 'start', slug: SLUG, turnstile_token: 'x' };
    const answers = [look(await apply(ctx)), look(await apply(start))]; if (admin) answers.push(look(await apply({ ...ctx, acceptance_session: admin })), look(await apply({ ...start, acceptance_session: admin })));
    need(answers.every((x) => x.startsWith('false|')), `an application step is open: ${answers.join(', ')}`);
    eq(await count('careers_upload_intents?select=*'), before, 'upload attempts opened');
    if (admin) eq((await staff(admin, { action: 'grant', document_id: '00000000-0000-4000-8000-000000000000' })).status, 401, 'the deactivated temporary Admin is still accepted as staff');
    return admin ? '' : 'temporary Admin session not available: visitor checks only';
  });
  await check('X03', 'contained: the real records are as before the run', async () => {
    const base = state.baseline; if (!base) throw new Skip('no baseline in the state file'); const now = await snapshot();
    eq([now['public_slugs'], now['real_applications'], (now['counts'] as Record<string, number>)['careers_clients']], [base['public_slugs'], base['real_applications'], (base['counts'] as Record<string, number>)['careers_clients']], 'public vacancies, real applications, clients');
  });
  process.exit(state.results.some((r) => r.phase === 'contained' && r.status === 'FAIL') ? 1 : 0);
} else if (phase === 'cleanup') {
  // After an emergency stop and acceptance-recover.sql. Erases every fictional application through the real erasure path.
  need((await rpc('careers_native_applications_enabled', {})).body === false && (await count('careers_jobs?select=*&slug=like.acceptance-test-*&status=in.(active,on_hold)')) === 0, 'not contained: execute acceptance-emergency-stop.sql first');
  if (!state.users.admin) {   // the state file is gone: the temporary Admin gets a new password
    const id = (await identities()).admin; need(id, 'the temporary Admin identity does not exist: erase the labelled fictional applications from the recruiter screen instead');
    const password = randomBytes(24).toString('base64url'), r = await call(`/auth/v1/admin/users/${id}`, { method: 'PUT', body: { password } }); need(r.status === 200, `the temporary Admin password could not be reset (${r.status})`);
    state.users.admin = { id: id!, password }; save();
  }
  const admin = await signIn('admin');
  await check('Y01', 'clean-up: every fictional application erased through the real erasure path; no fictional file left in either bucket', async () => {
    const left = await rest(`careers_applications?select=id,${TEST_JOBS}&anonymized_at=is.null`);
    for (const row of left) { const r = await staff(admin, { action: 'erase', application_id: row.id, reason: 'manual' }); need(r.status === 200, `erasure refused (${r.status} ${r.body?.code}); if 401: execute acceptance-recover.sql first`); }
    eq(await count(`careers_applications?select=id,${TEST_JOBS}&anonymized_at=is.null`), 0, 'fictional applications with personal data');
    const docs = await rest(`careers_application_documents?select=storage_path,deleted_at,application:careers_applications!inner(job:careers_jobs!inner(slug))&application.job.slug=like.acceptance-test-*`);
    for (const d of docs) eq([!!d.deleted_at, await stored('careers-cv', d.storage_path), await stored('careers-cv-quarantine', d.storage_path)], [true, false, false], 'document of a fictional application');
    // uploads that were started and never finished: their files are removed and the attempts closed
    for (const u of await rest('careers_upload_intents?select=id,storage_path&consumed_at=is.null&removed_at=is.null')) {
      const [folder, name] = String(u.storage_path).split('/'); await call(`/storage/v1/object/careers-cv-quarantine/${folder}/${name}`, { method: 'DELETE' });
      await call(`/rest/v1/careers_upload_intents?id=eq.${u.id}&consumed_at=is.null`, { method: 'PATCH', body: { removed_at: new Date().toISOString() } });
    }
    return `${left.length} erased now`;
  });
  console.log('\nNEXT: execute acceptance-teardown.sql, then: bun acceptance.ts finish');
  process.exit(state.results.some((r) => r.phase === 'cleanup' && r.status === 'FAIL') ? 1 : 0);
} else if (phase === 'finish') {
  const base = state.baseline ?? {};
  await check('F01', 'native applications are switched off again; no active native vacancy; the fictional vacancy is archived and was never public', async () => {
    eq([(await rpc('careers_native_applications_enabled', {})).body, await count('careers_jobs?select=*&status=eq.active&application_method=eq.native'), (await rest(`careers_jobs?select=status&slug=eq.${SLUG}`))[0]?.status ?? 'archived',   // no vacancy at all: the run ended before the setup
      await count('careers_public_positions?select=*&slug=like.acceptance-test-*'), await count('careers_jobs?select=*&slug=like.acceptance-test-*&status=neq.archived')], [false, 0, 'archived', 0, 0], 'state');
    eq((await apply({ action: 'context', slug: SLUG, language: 'en' })).body?.accepting, false, 'form');
  });
  await check('F02', 'temporary identities deleted; the staff register is as before the run', async () => {
    const found = { ...(await identities()), ...Object.fromEntries(Object.entries(state.users).map(([k, v]) => [k, v!.id])) } as Partial<Record<Who, string>>;   // also when the state file was lost
    for (const who of Object.keys(found) as Who[]) { const r = await call(`/auth/v1/admin/users/${found[who]}`, { method: 'DELETE' }); need([200, 404].includes(r.status), `the temporary identity ${who} could not be deleted (${r.status})`); delete state.users[who]; save(); }
    eq(Object.keys(await identities()).length, 0, 'temporary identities left');
    if (!state.baseline) throw new Skip('the state file was lost, so there is no baseline to compare the staff register with; compare with the read-only baseline taken before the run');
    eq(await rest('careers_admin_users?select=user_id,role,active&order=user_id'), base['staff'], 'staff register');
  });
  await check('F03', 'integrity: public vacancies, real records, buckets and stored files equal the state before the run', async () => {
    if (!state.baseline) throw new Skip('the state file was lost, so there is no baseline to compare with; compare with the read-only baseline taken before the run');
    const now = await snapshot(), c = now['counts'] as Record<string, number>, b = base['counts'] as Record<string, number>;
    eq([now['switch'], now['public_slugs'], now['real_applications'], now['buckets'], now['quarantine_objects'], now['released_objects']], [false, base['public_slugs'], base['real_applications'], base['buckets'], base['quarantine_objects'], base['released_objects']], 'state');
    eq([c['careers_public_positions'], c['careers_clients'], c['careers_admin_users']], [b['careers_public_positions'], b['careers_clients'], b['careers_admin_users']], 'unchanged tables');
    return `retained permanently: ${c['careers_jobs']! - b['careers_jobs']!} archived fictional vacancy, ${c['careers_applications']! - b['careers_applications']!} anonymized fictional applications, ${c['careers_erasure_log']! - b['careers_erasure_log']!} ledger entries, ${c['careers_privacy_notices']! - b['careers_privacy_notices']!} fictional notice records`;
  });
  // ---- report
  const order = ['prepare', 'resume', 'run', 'contained', 'cleanup', 'finish'], rows = state.results.filter((r) => order.includes(r.phase)).sort((x, y) => order.indexOf(x.phase) - order.indexOf(y.phase));
  const n = (s: string) => rows.filter((r) => r.status === s).length;
  const md = [`# Package 6 acceptance run: ${WHERE}`, '', `Started ${state.started ?? '?'}, finished ${new Date().toISOString()}. Fictional data only.`, '',
    `**${n('PASS')} passed, ${n('FAIL')} failed, ${n('NOT EXECUTED')} not executed.**${LOCAL ? ' Local simulation: sign-in, storage, Google identity, bot check, email and backup are stand-ins; hosted behaviour is NOT verified by this report.' : ''}`, '',
    '| Check | Result | What | Note |', '| --- | --- | --- | --- |', ...rows.map((r) => `| ${r.id} | ${r.status} | ${r.title.replace(/\|/g, '/')} | ${r.detail.replace(/\|/g, '/').replace(/\n/g, ' ')} |`), ''].join('\n');
  writeFileSync(join(WORK, 'acceptance-report.md'), md); writeFileSync(join(WORK, 'acceptance-report.json'), JSON.stringify({ where: WHERE, results: rows }, null, 1));
  console.log(`\n${n('PASS')} passed, ${n('FAIL')} failed, ${n('NOT EXECUTED')} not executed (${WHERE}). Report: ${join(WORK, 'acceptance-report.md')}`);
  if (!Object.keys(state.users).length) rmSync(STATE, { force: true });   // the temporary passwords are gone with it
  process.exit(n('FAIL') ? 1 : 0);
} else { console.error('phases: baseline | prepare | resume | run | finish | contain | contained | cleanup'); process.exit(2); }
process.exit(state.results.some((r) => r.phase === phase && r.status === 'FAIL') ? 1 : 0);
