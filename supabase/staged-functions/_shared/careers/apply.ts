// Public application endpoint logic: context -> start -> (browser uploads the PDF to one quarantine object) -> finalize.
// Nothing the browser sends is trusted: no path, status, reference, timestamp, identity link or security result.
import type { Config, LimitName } from './config.ts';
import { hmacHex, sha256Hex, type BotResult, type Db, type Log, type Store } from './ports.ts';
import { enqueueForReference } from './email.ts';
import { basicPdfCheck, sanitizeFilename, validateFields } from './validation.ts';

export interface Deps { db: Db; store: Store; verifyBot(token: unknown, ip: string | null): Promise<BotResult>; cfg: Config; log: Log; randomToken(): string; today(): string;
  /** true only for the session of an active Admin (acceptance-test vacancies); absent: such vacancies are always closed. */
  verifyAdminSession?(session: string): Promise<boolean> }
export interface ApplyRequest { method: string; contentType: string | null; body: string; ip: string | null; origin?: string }   // origin: what limits are counted against (defaults to ip)
export type Code = 'invalid' | 'closed' | 'disabled' | 'busy' | 'rate_limited' | 'bot_check_failed' | 'temporary' | 'notice_unavailable' | 'notice_changed'
  | 'consent_required' | 'attempt_unknown' | 'attempt_expired' | 'conflict' | 'cv_missing' | 'cv_invalid';
export interface ApplyResponse { status: number; body: Record<string, unknown> }

const STATUS: Record<Code, number> = { invalid: 422, closed: 409, disabled: 409, busy: 503, rate_limited: 429, bot_check_failed: 403, temporary: 503, notice_unavailable: 409,
  notice_changed: 409, consent_required: 422, attempt_unknown: 404, attempt_expired: 410, conflict: 409, cv_missing: 409, cv_invalid: 422 };
const fail = (code: Code, extra: Record<string, unknown> = {}): ApplyResponse => ({ status: STATUS[code], body: { ok: false, code, ...extra } });
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const SLUG = /^[a-z0-9]+(-[a-z0-9]+)*$/;
export const MAX_BODY = 32_768;
// Fictional vacancies of the hosted acceptance run. They are never public (Migration E), and this endpoint treats them
// as closed unless the request carries the session of a signed-in Admin, which is verified here on every step. Every
// other check (origin, limits, bot check, vacancy state, notice, document rules) applies to them unchanged.
export const ACCEPTANCE_PREFIX = 'acceptance-test-';
export const ACCEPTANCE_NOTICE = 'ACCEPTANCE-TEST';   // version prefix of the fictional notice; never valid for a real vacancy
const SESSION = /^[A-Za-z0-9._-]{20,4096}$/;
async function acceptancePass(p: Record<string, unknown>, d: Deps): Promise<boolean> {
  const s = p['acceptance_session'];
  if (typeof s !== 'string' || !SESSION.test(s) || !d.verifyAdminSession) return false;
  try { return (await d.verifyAdminSession(s)) === true; } catch { d.log('acceptance_check_unavailable'); return false; }
}
const closedContext: ApplyResponse = { status: 200, body: { ok: true, accepting: false, reason: 'closed' } };

/** Counts one hit per named limit. false = over a limit. Throws if the counter cannot be reached (callers then refuse). */
async function withinLimits(d: Deps, hits: Array<[LimitName, string]>): Promise<boolean> {
  const results = await Promise.all(hits.map(async ([name, subject]) => {
    const l = d.cfg.limits[name];
    return d.db.rpc<boolean>('careers_apply_limit_hit', { p_bucket: `${name}:${await hmacHex(d.cfg.limitKey, `${name}|${d.today()}|${subject}`)}`, p_window: l.window, p_max: l.max });
  }));
  return results.every((r) => r === true);
}
async function guarded(d: Deps, hits: Array<[LimitName, string]>): Promise<ApplyResponse | null> {
  try { return (await withinLimits(d, hits)) ? null : fail('rate_limited'); } catch { d.log('limit_unavailable'); return fail('temporary'); }   // fail safe
}
const invalid = async (d: Deps, origin: string, extra: Record<string, unknown> = {}): Promise<ApplyResponse> => {
  try { if (!(await withinLimits(d, [['invalid_origin', origin]]))) return fail('rate_limited'); } catch { return fail('temporary'); }
  return fail('invalid', extra);
};

async function currentNotice(d: Deps, language: string) {
  const rows = await d.db.select<{ id: string; version: string; language: string; effective_from: string; public_url: string; content_sha256: string }>('careers_privacy_notices',
    `select=id,version,language,effective_from,public_url,content_sha256&language=eq.${language}&effective_from=lte.now&order=effective_from.desc,created_at.desc,id.asc&limit=1`);
  return rows[0] ?? null;
}

export async function handleApply(req: ApplyRequest, d: Deps): Promise<ApplyResponse> {
  const origin = req.origin ?? req.ip ?? 'unknown';   // callers without a usable address share one strict bucket
  if (req.method !== 'POST') return { status: 405, body: { ok: false, code: 'invalid' } };
  if (!(req.contentType ?? '').toLowerCase().startsWith('application/json') || req.body.length > MAX_BODY) return invalid(d, origin);
  let p: Record<string, unknown>;
  try { const parsed = JSON.parse(req.body); if (!parsed || typeof parsed !== 'object' || Array.isArray(parsed)) throw new Error(); p = parsed; } catch { return invalid(d, origin); }
  try {
    if (p['action'] === 'context') return await context(p, d, origin);
    if (p['action'] === 'start') return await start(p, d, origin, req.ip);
    if (p['action'] === 'finalize') return await finalize(p, d, origin);
    return invalid(d, origin);
  } catch (e) {
    d.log('apply_error', { action: String(p['action']).slice(0, 20), kind: e instanceof Error ? e.name : 'unknown' });   // never the message, never candidate data
    return fail('temporary');
  }
}

async function context(p: Record<string, unknown>, d: Deps, origin: string): Promise<ApplyResponse> {
  const slug = p['slug'], language = p['language'];
  if (typeof slug !== 'string' || !SLUG.test(slug) || slug.length > 200 || (language !== 'en' && language !== 'es')) return invalid(d, origin);
  const limited = await guarded(d, [['context_origin', origin], ['context_global', 'all']]); if (limited) return limited;
  const test = slug.startsWith(ACCEPTANCE_PREFIX);
  if (test && !(await acceptancePass(p, d))) return closedContext;   // the same answer as for a vacancy that does not exist
  if ((await d.db.rpc<boolean>('careers_native_applications_enabled', {})) !== true) return { status: 200, body: { ok: true, accepting: false, reason: 'disabled' } };
  const jobs = await d.db.select<{ expires_at: string | null }>('careers_jobs', `select=expires_at&slug=eq.${slug}&status=eq.active&application_method=eq.native&or=(expires_at.is.null,expires_at.gt.now)&limit=1`);
  if (!jobs.length) return { status: 200, body: { ok: true, accepting: false, reason: 'closed' } };
  const notice = await currentNotice(d, language);
  // The fictional notice of the acceptance run is in force for acceptance-test vacancies only.
  if (!notice || (!test && notice.version.startsWith(ACCEPTANCE_NOTICE))) return { status: 200, body: { ok: true, accepting: false, reason: 'notice_unavailable' } };
  if (!d.cfg.turnstileSiteKey) return { status: 200, body: { ok: true, accepting: false, reason: 'disabled' } };   // the form could not pass the bot check
  return { status: 200, body: { ok: true, accepting: true, notice, max_bytes: d.cfg.maxBytes, turnstile_site_key: d.cfg.turnstileSiteKey } };
}

async function start(p: Record<string, unknown>, d: Deps, origin: string, ip: string | null): Promise<ApplyResponse> {
  const slug = p['slug'];
  if (typeof slug !== 'string' || !SLUG.test(slug) || slug.length > 200) return invalid(d, origin);
  const limited = await guarded(d, [['start_origin', origin], ['start_origin_day', origin], ['start_job', slug], ['start_global', 'all']]); if (limited) return limited;
  if (slug.startsWith(ACCEPTANCE_PREFIX) && !(await acceptancePass(p, d))) return fail('closed');
  // No upload authorization of any kind before the bot check succeeds.
  const bot = await d.verifyBot(p['turnstile_token'], ip);
  if (!bot.ok) {
    if (bot.reason === 'unavailable') { d.log('bot_check_unavailable'); return fail('temporary'); }
    try { await withinLimits(d, [['invalid_origin', origin]]); } catch { /* already refusing */ }
    return fail('bot_check_failed');
  }
  const token = d.randomToken();
  const opened = await d.db.rpc<{ ok: boolean; code?: Code; attempt_id?: string; storage_path?: string; expires_at?: string }>('careers_upload_intent_open',
    { p_slug: slug, p_token_sha256: await sha256Hex(token), p_ttl: `${d.cfg.attemptMinutes} minutes`, p_max_open_job: d.cfg.maxOpenPerJob, p_max_open_total: d.cfg.maxOpenTotal });
  if (!opened.ok || !opened.attempt_id || !opened.storage_path) return fail(opened.code === 'closed' || opened.code === 'disabled' || opened.code === 'busy' ? opened.code : 'temporary');
  // One signed address for exactly this object. The path never reaches the browser as something it could choose.
  const upload = await d.store.signUpload(d.cfg.quarantineBucket, opened.storage_path);
  return { status: 200, body: { ok: true, attempt_id: opened.attempt_id, attempt_token: token, expires_at: opened.expires_at,
    upload: { url: upload.url, token: upload.token, method: 'PUT', content_type: 'application/pdf', max_bytes: d.cfg.maxBytes } } };
}

async function finalize(p: Record<string, unknown>, d: Deps, origin: string): Promise<ApplyResponse> {
  const attempt = p['attempt_id'], token = p['attempt_token'], language = p['language'], notice = p['notice_id'];
  if (typeof attempt !== 'string' || !UUID.test(attempt) || typeof token !== 'string' || token.length < 32 || token.length > 200) return invalid(d, origin);
  const limited = await guarded(d, [['finalize_origin', origin], ['finalize_attempt', attempt], ['finalize_global', 'all']]); if (limited) return limited;
  if ((language !== 'en' && language !== 'es') || typeof notice !== 'string' || !UUID.test(notice) || typeof p['talent_pool_consent'] !== 'boolean') return invalid(d, origin);
  if (p['recruitment_consent'] !== true) return fail('consent_required');
  const checked = validateFields(p['fields']);
  if (!checked.ok) return invalid(d, origin, { fields: checked.fields });
  const tokenHash = await sha256Hex(token);
  const payload = { ...checked.fields, language, notice_id: notice, recruitment_consent: true, talent_pool_consent: p['talent_pool_consent'] };
  const intents = await d.db.select<{ storage_path: string; consumed_at: string | null; removed_at: string | null; expires_at: string; job: { slug: string } | null }>('careers_upload_intents', `select=storage_path,consumed_at,removed_at,expires_at,job:careers_jobs(slug)&id=eq.${attempt}&token_sha256=eq.${tokenHash}&limit=1`);
  const intent = intents[0];
  if (!intent || !intent.job) return fail('attempt_unknown');   // same answer for an unknown attempt and a wrong token
  if (intent.job.slug.startsWith(ACCEPTANCE_PREFIX)) { if (!(await acceptancePass(p, d))) return fail('closed'); }
  else if (!intent.consumed_at) { const inForce = await currentNotice(d, language); if (!inForce || inForce.version.startsWith(ACCEPTANCE_NOTICE)) return fail('notice_unavailable'); }
  if (!intent.consumed_at && (intent.removed_at || Date.parse(intent.expires_at) <= Date.now())) return fail('attempt_expired');
  let file: Record<string, unknown> | null = null;
  if (!intent.consumed_at) {
    const bytes = await d.store.download(d.cfg.quarantineBucket, intent.storage_path, d.cfg.maxBytes);
    if (!bytes) return fail('cv_missing');
    const verdict = basicPdfCheck(bytes, d.cfg.maxBytes);
    if (verdict !== 'ok') {
      // Compensating cleanup: the object is removed and the attempt ended at once. It is not marked as removed yet: the
      // signed upload address stays valid for two hours, so the attempt keeps counting as unfinished and the cleanup run
      // removes whatever may arrive at this location until then.
      await d.store.remove(d.cfg.quarantineBucket, [intent.storage_path]);
      await d.db.update('careers_upload_intents', `id=eq.${attempt}&consumed_at=is.null`, { expires_at: new Date().toISOString() });
      return fail('cv_invalid', { reason: verdict });
    }
    file = { filename: sanitizeFilename(p['cv_filename']), size_bytes: bytes.length, sha256: await sha256Hex(bytes) };
  }
  // One database call writes everything or nothing; repeating it for a finished attempt returns the first result.
  const r = await d.db.rpc<{ ok: boolean; code?: Code; reference?: string; replayed?: boolean }>('careers_submit_application',
    { p_attempt: attempt, p_token_sha256: tokenHash, p_payload: payload, p_file: file });
  if (r.ok && r.reference) {
    // The two emails are queued here on a best-effort basis; the email run queues them itself if this fails.
    try { await enqueueForReference(d.db, r.reference); } catch { d.log('email_enqueue_failed'); }
    return { status: 200, body: { ok: true, reference: r.reference } };   // says "received", never "safe" or "released"
  }
  return fail(r.code && r.code in STATUS ? r.code : 'temporary');
}
