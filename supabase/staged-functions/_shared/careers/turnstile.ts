import type { BotResult } from './ports.ts';
export interface TurnstileOptions { secret: string | undefined; hostnames: string[]; action: string; allowTestKeys?: boolean; timeoutMs?: number; fetchFn?: typeof fetch }
const DUMMY = /^[123]x0{10,}/;   // Cloudflare's published always-pass / always-fail / already-spent test secrets
/**
 * Server-side Turnstile check. Fails closed: no secret, a test secret outside tests, a timeout, a non-200 answer, an
 * unreadable answer or a Cloudflare-side error all count as "unavailable"; a wrong, expired or reused token, or one
 * issued for another site or action, counts as "invalid". Cloudflare itself rejects expired (5 min) and reused tokens.
 */
export async function verifyTurnstile(token: unknown, ip: string | null, o: TurnstileOptions): Promise<BotResult> {
  if (!o.secret) return { ok: false, reason: 'unavailable' };
  const test = DUMMY.test(o.secret);
  if (test && !o.allowTestKeys) return { ok: false, reason: 'unavailable' };
  if (typeof token !== 'string' || token.length < 1 || token.length > 2048) return { ok: false, reason: 'invalid' };
  let data: Record<string, unknown>;
  try {
    const body = new URLSearchParams({ secret: o.secret, response: token }); if (ip) body.set('remoteip', ip);
    const res = await (o.fetchFn ?? fetch)('https://challenges.cloudflare.com/turnstile/v0/siteverify', { method: 'POST', body, signal: AbortSignal.timeout(o.timeoutMs ?? 5000) });
    if (!res.ok) { await res.body?.cancel(); return { ok: false, reason: 'unavailable' }; }
    data = await res.json();
  } catch { return { ok: false, reason: 'unavailable' }; }
  if (!data || typeof data !== 'object' || typeof data['success'] !== 'boolean') return { ok: false, reason: 'unavailable' };
  if (data['success'] !== true) {
    const codes = Array.isArray(data['error-codes']) ? data['error-codes'].map(String) : [];
    return { ok: false, reason: codes.some((c) => c === 'internal-error' || c.startsWith('missing-input-secret') || c.startsWith('invalid-input-secret')) ? 'unavailable' : 'invalid' };
  }
  if (test) return { ok: true };   // test secrets answer for a placeholder site; reachable only when tests allow them
  if (typeof data['hostname'] !== 'string' || !o.hostnames.includes(data['hostname'].toLowerCase())) return { ok: false, reason: 'invalid' };
  if (data['action'] !== o.action) return { ok: false, reason: 'invalid' };
  return { ok: true };
}
