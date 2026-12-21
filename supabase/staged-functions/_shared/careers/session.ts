// Who a staff session belongs to. The sign-in service says whose session it is (and refuses an expired, revoked or
// forged one); the staff register says whether that person is active recruitment staff. Used by the staff endpoint and
// by the acceptance-test gate of the application endpoint. Throws when either service cannot answer (callers refuse).
import type { Db } from './ports.ts';

export interface Staff { id: string; role: 'admin' | 'editor' }
export const SESSION = /^[A-Za-z0-9._-]{20,4096}$/;
export async function staffOfSession(baseUrl: string, publicKey: string, db: Db, session: string, fetchFn: typeof fetch = fetch): Promise<Staff | null> {
  if (!SESSION.test(session)) return null;
  const res = await fetchFn(`${baseUrl}/auth/v1/user`, { signal: AbortSignal.timeout(8000), headers: { apikey: publicKey, Authorization: `Bearer ${session}` } });
  if (res.status === 401 || res.status === 403) { await res.body?.cancel(); return null; }
  if (!res.ok) { await res.body?.cancel(); throw new Error('auth'); }
  const id = (await res.json())?.id;
  if (typeof id !== 'string' || !/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/.test(id)) return null;
  const row = (await db.select<{ role: string }>('careers_admin_users', `select=role&user_id=eq.${id}&active=is.true`))[0];
  return row && (row.role === 'admin' || row.role === 'editor') ? { id, role: row.role } : null;
}
