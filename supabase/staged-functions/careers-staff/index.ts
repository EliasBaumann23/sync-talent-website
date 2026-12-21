// STAGED (Package 5, NOT deployed). Endpoint for signed-in recruitment staff: authorize and deliver a CV download,
// erase an application. Every request needs the staff member's own session; nothing here is public.
import { handleStaff, type Staff, type StaffDeps } from '../_shared/careers/staff.ts';
import { backup, backupCopies, db, defaults, env, list, log, serviceKey, store, url } from '../_shared/careers/runtime.ts';

const publicKey = env('SUPABASE_ANON_KEY');   // provided by the platform; identifies the project, grants nothing by itself
const origins = list('CAREERS_ALLOWED_ORIGINS');
const call = (path: string, session: string, init: RequestInit = {}) => fetch(`${url}${path}`, { ...init, signal: AbortSignal.timeout(8000), headers: { apikey: publicKey, Authorization: `Bearer ${session}`, 'Content-Type': 'application/json' } });
const deps: StaffDeps = {
  db, store, quarantineBucket: defaults.quarantineBucket, releasedBucket: defaults.releasedBucket, maxBytes: defaults.maxBytes, copies: backupCopies(backup), log, nowMs: () => Date.now(),
  randomToken: () => Array.from(crypto.getRandomValues(new Uint8Array(32)), (b) => b.toString(16).padStart(2, '0')).join(''),
  // The sign-in service says who the session belongs to (and refuses an expired, revoked or forged one); the staff register says whether that person is active staff.
  async verifyStaff(session): Promise<Staff | null> {
    const res = await call('/auth/v1/user', session);
    if (res.status === 401 || res.status === 403) { await res.body?.cancel(); return null; }
    if (!res.ok) { await res.body?.cancel(); throw new Error('auth'); }
    const id = (await res.json())?.id;
    if (typeof id !== 'string' || !/^[0-9a-f-]{36}$/.test(id)) return null;
    const row = (await db.select<{ role: string }>('careers_admin_users', `select=role&user_id=eq.${id}&active=is.true`))[0];
    return row && (row.role === 'admin' || row.role === 'editor') ? { id, role: row.role } : null;
  },
  async asStaff<T>(session: string, fn: string, args: Record<string, unknown>): Promise<T> {
    const res = await call(`/rest/v1/rpc/${fn}`, session, { method: 'POST', body: JSON.stringify(args) });
    if (!res.ok) { await res.body?.cancel(); throw new Error('rpc'); }
    return res.json();
  },
};
const ready = /^https:\/\/[a-z0-9]{20}\.supabase\.co$/.test(url) && serviceKey.length >= 32 && publicKey.length >= 20 && origins.length > 0;

Deno.serve(async (req) => {
  const origin = (req.headers.get('origin') ?? '').toLowerCase(), allowed = origins.includes(origin);
  const headers: Record<string, string> = { 'Cache-Control': 'no-store', 'X-Content-Type-Options': 'nosniff', Vary: 'Origin',
    ...(allowed ? { 'Access-Control-Allow-Origin': origin, 'Access-Control-Allow-Headers': 'content-type, apikey, authorization', 'Access-Control-Allow-Methods': 'POST, OPTIONS', 'Access-Control-Expose-Headers': 'content-disposition', 'Access-Control-Max-Age': '600' } : {}) };
  const json = (status: number, body: unknown) => new Response(JSON.stringify(body), { status, headers: { ...headers, 'Content-Type': 'application/json' } });
  if (req.method === 'OPTIONS') return new Response(null, { status: allowed ? 204 : 403, headers });
  if (!allowed || !ready) { await req.body?.cancel(); return json(allowed ? 503 : 403, { ok: false, code: 'temporary' }); }
  let body: unknown = null; try { const text = await req.text(); if (text.length <= 4096) body = JSON.parse(text); } catch { /* refused by the handler */ }
  const r = await handleStaff({ method: req.method, authorization: req.headers.get('authorization'), body }, deps);
  if ('file' in r) return new Response(r.file as BodyInit, { status: 200, headers: { ...headers, 'Content-Type': 'application/pdf', 'Content-Length': String(r.file.length), 'Content-Disposition': `attachment; filename="${r.filename}"` } });
  return json(r.status, r.body);
});
