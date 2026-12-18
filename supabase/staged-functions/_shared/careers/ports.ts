// The outside world, as the application logic sees it. Real implementations are wired in each function's index.ts;
// the isolated tests supply the real database client and controlled stand-ins for the rest.
export interface Db {
  rpc<T = unknown>(fn: string, args: Record<string, unknown>): Promise<T>;                       // throws on any error
  select<T = Record<string, unknown>>(table: string, query: string): Promise<T[]>;               // PostgREST query string
  update(table: string, query: string, patch: Record<string, unknown>): Promise<number>;         // rows changed
}
export interface Store {
  signUpload(bucket: string, path: string): Promise<{ url: string; token: string }>;             // one object, no overwrite
  download(bucket: string, path: string, maxBytes: number): Promise<Uint8Array | null>;          // null: missing or too large
  put(bucket: string, path: string, bytes: Uint8Array): Promise<void>;                           // refuses to overwrite
  remove(bucket: string, paths: string[]): Promise<void>;                                         // missing objects are not an error
}
export type BotResult = { ok: true } | { ok: false; reason: 'invalid' | 'unavailable' };
export type Log = (event: string, fields?: Record<string, string | number | boolean | null>) => void;

export function restDb(baseUrl: string, serviceKey: string, fetchFn: typeof fetch = fetch, timeoutMs = 8000): Db {
  const headers = { apikey: serviceKey, Authorization: `Bearer ${serviceKey}`, 'Content-Type': 'application/json' };
  const call = async (path: string, init: RequestInit) => {
    const res = await fetchFn(`${baseUrl}${path}`, { ...init, headers: { ...headers, ...(init.headers ?? {}) }, signal: AbortSignal.timeout(timeoutMs) });
    if (!res.ok) { await res.body?.cancel(); throw new Error(`database request failed (${res.status})`); }   // the database's own message is never passed on
    return res;
  };
  return {
    async rpc(fn, args) { return (await call(`/rpc/${fn}`, { method: 'POST', body: JSON.stringify(args) })).json(); },
    async select(table, query) { return (await call(`/${table}?${query}`, { method: 'GET' })).json(); },
    async update(table, query, patch) {
      const rows = await (await call(`/${table}?${query}`, { method: 'PATCH', body: JSON.stringify(patch), headers: { Prefer: 'return=representation' } })).json();
      return Array.isArray(rows) ? rows.length : 0;
    },
  };
}
export async function sha256Hex(data: Uint8Array | string): Promise<string> {
  const bytes = typeof data === 'string' ? new TextEncoder().encode(data) : data;
  return Array.from(new Uint8Array(await crypto.subtle.digest('SHA-256', bytes as BufferSource)), (b) => b.toString(16).padStart(2, '0')).join('');
}
export async function hmacHex(key: string, message: string): Promise<string> {
  const k = await crypto.subtle.importKey('raw', new TextEncoder().encode(key), { name: 'HMAC', hash: 'SHA-256' }, false, ['sign']);
  return Array.from(new Uint8Array(await crypto.subtle.sign('HMAC', k, new TextEncoder().encode(message))), (b) => b.toString(16).padStart(2, '0')).join('');
}
export function safeEqual(a: string, b: string): boolean {
  if (a.length !== b.length) return false;
  let d = 0; for (let i = 0; i < a.length; i++) d |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return d === 0;
}
