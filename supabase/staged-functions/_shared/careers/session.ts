// Who a staff session belongs to. The sign-in service says whose session it is (and refuses an expired, revoked or
// forged one); the staff register says whether that person is active recruitment staff. Used by the staff endpoint and
// by the acceptance-test gate of the application endpoint. Throws when either service cannot answer (callers refuse).
import type { Db } from './ports.ts';

export interface Staff { id: string; role: 'admin' | 'editor' }
export const SESSION = /^[A-Za-z0-9._-]{20,4096}$/;
/** The assurance level a session token states (read only AFTER the sign-in service has accepted the token). */
export function sessionLevel(session: string): string | null {
  try {
    const part = session.split('.')[1] ?? '';
    const text = atob(part.replace(/-/g, '+').replace(/_/g, '/').padEnd(Math.ceil(part.length / 4) * 4, '='));
    const aal = (JSON.parse(text) as { aal?: unknown }).aal;
    return typeof aal === 'string' ? aal : null;
  } catch { return null; }
}
export async function staffOfSession(baseUrl: string, publicKey: string, db: Db, session: string, fetchFn: typeof fetch = fetch): Promise<Staff | null> {
  if (!SESSION.test(session)) return null;
  const res = await fetchFn(`${baseUrl}/auth/v1/user`, { signal: AbortSignal.timeout(8000), headers: { apikey: publicKey, Authorization: `Bearer ${session}` } });
  if (res.status === 401 || res.status === 403) { await res.body?.cancel(); return null; }
  if (!res.ok) { await res.body?.cancel(); throw new Error('auth'); }
  const id = (await res.json())?.id;
  if (typeof id !== 'string' || !/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/.test(id)) return null;
  const row = (await db.select<{ role: string }>('careers_admin_users', `select=role&user_id=eq.${id}&active=is.true`))[0];
  if (!row || (row.role !== 'admin' && row.role !== 'editor')) return null;
  // Two-step sign-in. A session that passed the second step is accepted as before. Any other session is put to the
  // database AS THAT SESSION: careers_role() is the single switch (Migration G makes it answer only for a two-step
  // session). Before Migration G it answers for every staff session, so nothing changes until enforcement is installed;
  // afterwards a password-only session is refused here exactly as it is refused by every access rule.
  if (sessionLevel(session) !== 'aal2') {
    const asked = await fetchFn(`${baseUrl}/rest/v1/rpc/careers_role`, { method: 'POST', body: '{}', signal: AbortSignal.timeout(8000), headers: { apikey: publicKey, Authorization: `Bearer ${session}`, 'Content-Type': 'application/json' } });
    if (!asked.ok) { await asked.body?.cancel(); throw new Error('auth'); }
    if ((await asked.json()) !== row.role) return null;
  }
  return { id, role: row.role };
}
