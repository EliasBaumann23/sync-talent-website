// Verification of the Google-signed identity token the inspection worker presents (Revision 3, keyless).
// The worker runs on Cloud Run as one dedicated service account and obtains the token from the platform's metadata
// server; no key exists outside Google. Accepted here: a token signed by one of Google's published keys, issued by
// Google, for THIS endpoint as its only audience, unexpired, and for exactly the configured service account (immutable
// numeric subject AND verified e-mail). Nothing here is logged; errors carry a code, never a token or a claim value.
import { readBoundedJson } from './scanner.ts';

export const GOOGLE_JWKS_URL = 'https://www.googleapis.com/oauth2/v3/certs';                 // fixed; never taken from a token
export const GOOGLE_ISSUERS: readonly string[] = ['https://accounts.google.com', 'accounts.google.com'];
export const MAX_TOKEN_CHARS = 4096, CLOCK_SKEW_S = 60, MAX_TOKEN_LIFETIME_S = 3900;          // Google issues one-hour tokens
export const KEYS_MIN_TTL_MS = 5 * 60_000, KEYS_MAX_TTL_MS = 12 * 3600_000;                   // the published max-age, kept within these bounds
export const KEYS_REFRESH_MIN_INTERVAL_MS = 60_000, MAX_KEYS = 8, KEYS_TIMEOUT_MS = 5000;

export interface Identity { sub: string; email: string }
export interface IdentityConfig { audience: string; subject: string; email: string }
export class IdentityError extends Error { constructor(public code: string) { super('identity refused'); } }
const refuse = (code: string): never => { throw new IdentityError(code); };
const b64 = (s: string) => Uint8Array.from(atob(s.replace(/-/g, '+').replace(/_/g, '/')), (c) => c.charCodeAt(0));
const json = (part: string): Record<string, unknown> => {
  let v: unknown; try { v = JSON.parse(new TextDecoder('utf-8', { fatal: true }).decode(b64(part))); } catch { return refuse('malformed'); }
  return v && typeof v === 'object' && !Array.isArray(v) ? (v as Record<string, unknown>) : refuse('malformed');
};

export function googleVerifier(cfg: IdentityConfig, fetchFn: typeof fetch = fetch, nowMs: () => number = () => Date.now()): (token: unknown) => Promise<Identity> {
  let keys = new Map<string, CryptoKey>(), expires = 0, lastFetch = -Infinity, loading: Promise<void> | null = null;
  // The whole key set is replaced by each successful download: a key Google has withdrawn is gone at once.
  const load = async () => {
    lastFetch = nowMs();
    const res = await fetchFn(GOOGLE_JWKS_URL, { method: 'GET', signal: AbortSignal.timeout(KEYS_TIMEOUT_MS), redirect: 'error' });
    if (!res.ok) { await res.body?.cancel(); throw new Error('keys'); }
    const list = ((await readBoundedJson(res)) as Record<string, unknown> | null)?.['keys'];
    if (!Array.isArray(list) || list.length === 0 || list.length > MAX_KEYS) throw new Error('keys');
    const next = new Map<string, CryptoKey>();
    for (const k of list as Array<Record<string, unknown>>) {
      const kid = k?.['kid'], n = k?.['n'], e = k?.['e'];
      if (k?.['kty'] !== 'RSA' || (k['alg'] !== undefined && k['alg'] !== 'RS256') || (k['use'] !== undefined && k['use'] !== 'sig')) continue;
      if (typeof kid !== 'string' || !kid || kid.length > 100 || typeof n !== 'string' || n.length < 342 || typeof e !== 'string') continue;   // 2048-bit keys or longer
      next.set(kid, await crypto.subtle.importKey('jwk', { kty: 'RSA', n, e, alg: 'RS256', ext: true }, { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' }, false, ['verify']));
    }
    if (!next.size) throw new Error('keys');
    const age = /(?:^|[,\s])max-age=(\d{1,8})/.exec(res.headers.get('cache-control') ?? '');
    keys = next; expires = nowMs() + Math.min(KEYS_MAX_TTL_MS, Math.max(KEYS_MIN_TTL_MS, age ? Number(age[1]) * 1000 : 0));
  };
  const refresh = () => (loading ??= load().finally(() => { loading = null; }));   // one download at a time, shared by concurrent requests
  const keyFor = async (kid: string): Promise<CryptoKey> => {
    // Expired keys are never used. A download is attempted at most once a minute, whatever arrives.
    if (nowMs() >= expires) {
      if (nowMs() - lastFetch >= KEYS_REFRESH_MIN_INTERVAL_MS || loading) { try { await refresh(); } catch { /* refused below */ } }
      if (nowMs() >= expires) return refuse('keys_unavailable');
    }
    let key = keys.get(kid);
    // Rotation: a key identifier not seen yet triggers one early download (same once-a-minute bound).
    if (!key && (nowMs() - lastFetch >= KEYS_REFRESH_MIN_INTERVAL_MS || loading)) { try { await refresh(); } catch { /* the current keys stay */ } key = keys.get(kid); }
    return key ?? refuse('key_unknown');
  };
  return async (token) => {
    if (typeof token !== 'string' || token.length > MAX_TOKEN_CHARS || !/^[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/.test(token)) return refuse('malformed');
    const [h, p, s] = token.split('.') as [string, string, string];
    const header = json(h), c = json(p), kid = header['kid'];
    if (header['alg'] !== 'RS256' || (header['typ'] !== undefined && header['typ'] !== 'JWT')) return refuse('algorithm');   // never "none", never a shared-secret algorithm
    if (typeof kid !== 'string' || !kid || kid.length > 100) return refuse('malformed');
    // Claims first: a token that could not be accepted anyway costs no key download and no signature check.
    // Nothing is ACCEPTED before the signature below has been verified.
    const now = nowMs() / 1000, exp = c['exp'], iat = c['iat'], nbf = c['nbf'];
    if (typeof c['iss'] !== 'string' || !GOOGLE_ISSUERS.includes(c['iss'])) return refuse('issuer');
    if (typeof c['aud'] !== 'string' || c['aud'] !== cfg.audience) return refuse('audience');             // exactly this endpoint; a list is refused
    if (typeof c['sub'] !== 'string' || c['sub'] !== cfg.subject) return refuse('subject');
    if (c['email'] !== cfg.email || c['email_verified'] !== true) return refuse('email');
    if (typeof exp !== 'number' || !Number.isFinite(exp) || typeof iat !== 'number' || !Number.isFinite(iat)) return refuse('malformed');
    if (exp <= now) return refuse('expired');
    if (iat > now + CLOCK_SKEW_S || (nbf !== undefined && (typeof nbf !== 'number' || nbf > now + CLOCK_SKEW_S))) return refuse('not_yet_valid');
    if (exp - iat > MAX_TOKEN_LIFETIME_S || exp <= iat) return refuse('lifetime');
    const key = await keyFor(kid);
    let ok = false; try { ok = await crypto.subtle.verify('RSASSA-PKCS1-v1_5', key, b64(s), new TextEncoder().encode(`${h}.${p}`)); } catch { ok = false; }
    if (!ok) return refuse('signature');
    return { sub: cfg.subject, email: cfg.email };
  };
}
