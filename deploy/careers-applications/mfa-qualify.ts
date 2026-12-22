// HOSTED QUALIFICATION of two-step sign-in enforcement (after Migration G). PREPARED, NOT AUTHORIZED, NOT EXECUTED.
// One temporary Editor identity without any data of its own; no candidate data is read; nothing is submitted.
//   bun mfa-qualify.ts selftest   offline: the code generator against the published test vector (RFC 6238)
//   bun mfa-qualify.ts status     read-only: active staff and their confirmed authenticators (the lockout prerequisite)
//   bun mfa-qualify.ts prepare    creates ONE temporary identity                     (then: mfa-qualify-open.sql)
//   bun mfa-qualify.ts run        Q01 to Q09                                         (then: mfa-qualify-close.sql)
//   bun mfa-qualify.ts finish     deletes the temporary identity and checks that nothing of it remains
// Interrupted or failed: mfa-qualify-close.sql (never refuses), then "finish". Both can be repeated.
// Reads SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY, SUPABASE_PUBLISHABLE_KEY. Prints no key, password, session, secret or code.
import { createHmac, randomBytes, randomUUID } from 'node:crypto';
import { chmodSync, existsSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';

const env = process.env, phase = process.argv[2] ?? '';
const BASE = (env['SUPABASE_URL'] ?? '').replace(/\/+$/, ''), SERVICE = env['SUPABASE_SERVICE_ROLE_KEY'] ?? '', ANON = env['SUPABASE_PUBLISHABLE_KEY'] ?? env['SUPABASE_ANON_KEY'] ?? '';
const SITE = 'https://sync-talent.io', EMAIL = 'atlas-mfa-check@example.invalid', WORK = env['MFA_QUALIFY_DIR'] ?? '/tmp/atlas-mfa-qualify', STATE = join(WORK, 'state.json');
const SENTENCE = 'Elias authorized the hosted qualification of two-step sign-in enforcement';
interface State { user?: { id: string; password: string }; staff?: unknown; results: Array<{ id: string; title: string; status: string; detail: string }> }

/** Time-based one-time code (RFC 6238: SHA-1, 30 seconds, 6 digits) from a base32 secret. */
export function totp(secret: string, atMs: number): string {
  let bits = ''; for (const c of secret.replace(/=+$/, '').toUpperCase()) { const v = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567'.indexOf(c); if (v < 0) throw new Error('secret is not base32'); bits += v.toString(2).padStart(5, '0'); }
  const key = Buffer.from((bits.match(/.{8}/g) ?? []).map((b) => parseInt(b, 2)));
  const counter = Buffer.alloc(8); counter.writeBigUInt64BE(BigInt(Math.floor(atMs / 30_000)));
  const h = createHmac('sha1', key).update(counter).digest(), o = h[h.length - 1]! & 15;
  return String((((h[o]! & 127) << 24) | (h[o + 1]! << 16) | (h[o + 2]! << 8) | h[o + 3]!) % 1_000_000).padStart(6, '0');
}
if (phase === 'selftest') {
  const ok = totp('GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ', 59_000) === '287082' && totp('GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ', 1111111109_000) === '081804' && totp('GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ', 1234567890_000) === '005924';
  console.log(ok ? 'PASS  code generator equals the RFC 6238 test vectors' : 'FAIL  code generator'); process.exit(ok ? 0 : 1);
}
if (!['status', 'prepare', 'run', 'finish'].includes(phase)) { console.error('phase: selftest | status | prepare | run | finish'); process.exit(2); }
if (!/^https:\/\/whshftshatlasonqjsxe\.supabase\.co$/.test(BASE) || SERVICE.length < 30 || ANON.length < 20) { console.error('SUPABASE_URL (the Atlas project), SUPABASE_SERVICE_ROLE_KEY and SUPABASE_PUBLISHABLE_KEY are required'); process.exit(2); }
if (phase !== 'status' && env['MFA_QUALIFY_AUTHORIZED'] !== SENTENCE) { console.error(`This phase changes the hosted project. It runs only with MFA_QUALIFY_AUTHORIZED="${SENTENCE}".`); process.exit(2); }
mkdirSync(WORK, { recursive: true });
const state: State = existsSync(STATE) ? JSON.parse(readFileSync(STATE, 'utf8')) : { results: [] };
const save = () => { writeFileSync(STATE, JSON.stringify(state)); chmodSync(STATE, 0o600); };

async function call(path: string, o: { method?: string; key?: string; body?: unknown; headers?: Record<string, string> } = {}): Promise<{ status: number; body: any; headers: Headers }> {
  const key = o.key ?? 'service', bearer = key === 'service' ? SERVICE : key === 'anon' ? ANON : key;
  const res = await fetch(`${BASE}${path}`, { method: o.method ?? (o.body === undefined ? 'GET' : 'POST'), signal: AbortSignal.timeout(30_000),
    headers: { apikey: key === 'service' ? SERVICE : ANON, Authorization: `Bearer ${bearer}`, ...(o.body === undefined ? {} : { 'Content-Type': 'application/json' }), ...o.headers },
    body: o.body === undefined ? undefined : JSON.stringify(o.body) });
  const text = await res.text(); let body: any = null; try { body = text ? JSON.parse(text) : null; } catch { body = null; }
  return { status: res.status, body, headers: res.headers };
}
const need = (ok: unknown, what: string) => { if (!ok) throw new Error(what); };
const role = async (session: string) => { const r = await call('/rest/v1/rpc/careers_role', { key: session, body: {} }); need(r.status === 200, `careers_role could not be asked (${r.status})`); return r.body as string | null; };
const jobs = async (key: string) => { const r = await call('/rest/v1/careers_jobs?select=id', { key, method: 'HEAD', headers: { Prefer: 'count=exact' } }); const m = /\/(\d+)$/.exec(r.headers.get('content-range') ?? ''); need(m, `vacancies could not be counted (${r.status})`); return Number(m![1]); };
const staffFn = async (session: string) => (await call('/functions/v1/careers-staff', { key: session, body: { action: 'grant', document_id: randomUUID() }, headers: { Origin: SITE } })).status;
const level = (session: string) => { try { return (JSON.parse(Buffer.from(session.split('.')[1] ?? '', 'base64url').toString()) as { aal?: string }).aal ?? null; } catch { return null; } };
const register = () => call('/rest/v1/careers_admin_users?select=user_id,role,active&order=user_id').then((r) => { need(r.status === 200, `the staff register could not be read (${r.status})`); return r.body as Array<{ user_id: string; role: string; active: boolean }>; });
const factors = async (id: string) => { const r = await call(`/auth/v1/admin/users/${id}/factors`); need(r.status === 200 && Array.isArray(r.body), `authenticators could not be listed (${r.status})`); return (r.body as Array<{ factor_type: string; status: string }>).filter((f) => f.factor_type === 'totp' && f.status === 'verified').length; };
async function identity(): Promise<string | null> {
  for (let page = 1; page <= 20; page++) {
    const r = await call(`/auth/v1/admin/users?page=${page}&per_page=200`); need(r.status === 200, `the sign-in identities could not be listed (${r.status})`);
    const list = (r.body?.users ?? []) as Array<{ id: string; email?: string }>, u = list.find((x) => x.email === EMAIL); if (u) return u.id; if (list.length < 200) break;
  }
  return null;
}
async function signIn(): Promise<string> {
  need(state.user, 'no temporary identity: run "prepare" first');
  const r = await call('/auth/v1/token?grant_type=password', { key: 'anon', body: { email: EMAIL, password: state.user!.password } });
  need(r.status === 200 && typeof r.body?.access_token === 'string', `sign-in failed (${r.status})`); return r.body.access_token;
}
let failed = 0;
async function check(id: string, title: string, run: () => Promise<string | void>): Promise<boolean> {
  let status = 'PASS', detail = ''; try { detail = (await run()) ?? ''; } catch (e) { status = 'FAIL'; failed += 1; detail = e instanceof Error ? e.message : String(e); }
  state.results = state.results.filter((r) => r.id !== id); state.results.push({ id, title, status, detail: detail.slice(0, 300) }); save();
  console.log(`${status}  ${id} ${title}${detail ? `\n        ${detail.slice(0, 300)}` : ''}`); return status === 'PASS';
}

if (phase === 'status') {
  let without = 0, adminTwo = false;
  for (const s of await register()) { if (!s.active) continue; const n = await factors(s.user_id); if (n === 0) without += 1; if (s.role === 'admin' && n >= 2) adminTwo = true; console.log(`active ${s.role}: ${n} confirmed authenticator(s)`); }
  console.log(without === 0 && adminTwo ? 'READY: every active staff member has an authenticator and an Admin has two' : 'NOT READY for enforcement (Migration G would refuse)');
  process.exit(without === 0 && adminTwo ? 0 : 1);
} else if (phase === 'prepare') {
  await check('P01', 'one temporary sign-in identity created (no email is sent to it; "finish" deletes it)', async () => {
    need(!(await identity()), 'a temporary identity already exists'); state.staff = await register();
    const password = randomBytes(24).toString('base64url'), r = await call('/auth/v1/admin/users', { body: { email: EMAIL, password, email_confirm: true } });
    need(r.status === 200 && typeof r.body?.id === 'string', `the identity was not created (${r.status})`); state.user = { id: r.body.id, password }; save();
  });
} else if (phase === 'run') {
  const all = await jobs('service'); let first = '', two = '', later = '', factor = '';
  const closed = async (s: string, who: string) => { need((await role(s)) === null, `${who}: the database gives a role`); need((await jobs(s)) === 0, `${who}: vacancies are readable`); need((await staffFn(s)) === 401, `${who}: the staff function did not refuse`); };
  const go = await check('Q01', 'a password-only session of a registered staff member has no role in the database', async () => { need(all > 0, 'no vacancy exists to test reading with'); first = await signIn(); need(level(first) === 'aal1', 'the session is not password-only'); need((await role(first)) === null, 'the database gives a role: enforcement is NOT in effect'); });
  if (go) {
    await check('Q02', 'that session reads no vacancy through the access rules', async () => { need((await jobs(first)) === 0, 'vacancies are readable'); return `0 of ${all}`; });
    await check('Q03', 'that session is refused by the staff function (CV download and erasure path)', async () => { const s = await staffFn(first); need(s === 401, `answered ${s}`); });
    const up = await check('Q04', 'an authenticator is registered and confirmed with a code; the session becomes two-step', async () => {
      const e = await call('/auth/v1/factors', { key: first, body: { factor_type: 'totp', friendly_name: 'qualification' } }); need(e.status === 200 && typeof e.body?.totp?.secret === 'string', `registration failed (${e.status})`); factor = e.body.id;
      const c = await call(`/auth/v1/factors/${factor}/challenge`, { key: first, body: {} }); need(c.status === 200 && typeof c.body?.id === 'string', `challenge failed (${c.status})`);
      const v = await call(`/auth/v1/factors/${factor}/verify`, { key: first, body: { challenge_id: c.body.id, code: totp(e.body.totp.secret, Date.now()) } }); need(v.status === 200 && typeof v.body?.access_token === 'string', `the code was not accepted (${v.status})`);
      two = v.body.access_token; need(level(two) === 'aal2', 'the new session is not two-step');
    });
    if (up) {
      await check('Q05', 'the two-step session has its role (Editor) and reads vacancies', async () => { need((await role(two)) === 'editor', 'no Editor role'); const n = await jobs(two); need(n > 0, 'no vacancy readable'); return `${n} of ${all}`; });
      await check('Q06', 'the two-step session is accepted by the staff function (an unknown document is "not available", not "unauthorized")', async () => { const s = await staffFn(two); need(s !== 401 && s < 500, `answered ${s}`); return `answer ${s}`; });
      await check('Q07', 'the session opened before the authenticator existed, and a new password-only session, are still closed everywhere', async () => { await closed(first, 'earlier session'); later = await signIn(); need(level(later) === 'aal1', 'the new session is not password-only'); await closed(later, 'new session'); });
      await check('Q08', 'with the password alone nobody can register a further authenticator', async () => { const r = await call('/auth/v1/factors', { key: later, body: { factor_type: 'totp', friendly_name: 'intruder' } }); need(r.status >= 400, `the sign-in service allowed it (${r.status})`); return `refused (${r.status})`; });
      await check('Q09', 'with the password alone nobody can remove the authenticator', async () => { const r = await call(`/auth/v1/factors/${factor}`, { key: later, method: 'DELETE' }); need(r.status >= 400 && (await factors(state.user!.id)) === 1, `the sign-in service allowed it (${r.status})`); return `refused (${r.status})`; });
    }
  }
  console.log(`${state.results.filter((r) => /^Q/.test(r.id) && r.status === 'PASS').length} passed, ${failed} failed. Next: mfa-qualify-close.sql, then "finish".`);
} else {
  await check('F01', 'temporary identity deleted; staff register as before; no authenticator of it remains', async () => {
    const id = state.user?.id ?? (await identity()); if (id) { const r = await call(`/auth/v1/admin/users/${id}`, { method: 'DELETE' }); need([200, 404].includes(r.status), `the identity could not be deleted (${r.status})`); }
    need((await identity()) === null, 'the identity still exists'); const now = await register();
    need(!id || !now.some((s) => s.user_id === id), 'the identity is still in the staff register (run mfa-qualify-close.sql first)');
    if (state.staff) need(JSON.stringify(now) === JSON.stringify(state.staff), 'the staff register differs from before');
    delete state.user; save();
  });
}
process.exit(failed ? 1 : 0);
