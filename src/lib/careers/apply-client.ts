// The browser's side of a candidate application: context -> start -> upload to one private location -> finalize.
// Candidate details live in memory only for the duration of the call: nothing is written to storage, cookies, the
// address bar, logs or analytics, and nothing is sent anywhere but the application endpoint and the upload address it issues.
import type { ApplicationSubmission, FailureReason, Lang, PrivacyNoticeContent, SubmissionResult, SubmitApplication } from './application';
import { findNotice, noticeChecksum } from './privacy-notices';

const BASE = (import.meta.env['VITE_SUPABASE_URL'] as string | undefined) ?? '';
const KEY = (import.meta.env['VITE_SUPABASE_PUBLISHABLE_KEY'] as string | undefined) ?? '';
const ENDPOINT = `${BASE}/functions/v1/careers-apply`;

export interface ServerNotice { id: string; version: string; language: Lang; effectiveDate: string }
export type ApplyContext =
  | { accepting: true; notice: ServerNotice; siteKey: string; maxBytes: number }
  | { accepting: false; reason: 'closed' | 'disabled' };
type Answer = { status: number; body: Record<string, unknown> };

async function post(body: unknown, timeoutMs = 30_000): Promise<Answer> {
  const res = await fetch(ENDPOINT, { method: 'POST', headers: { 'Content-Type': 'application/json', apikey: KEY }, body: JSON.stringify(body), signal: AbortSignal.timeout(timeoutMs), credentials: 'omit', cache: 'no-store', referrerPolicy: 'no-referrer' });
  let parsed: unknown = null;
  try { parsed = await res.json(); } catch { /* treated as a failure below */ }
  return { status: res.status, body: parsed && typeof parsed === 'object' ? (parsed as Record<string, unknown>) : {} };
}

/** Only the Admin acceptance page passes these: the Admin's own session (verified by the server on every step) and the fictional notice. */
export interface AcceptanceOptions { session: () => Promise<string | null>; notices: readonly PrivacyNoticeContent[] }
const withSession = async (body: Record<string, unknown>, acceptance?: AcceptanceOptions) => (acceptance ? { ...body, acceptance_session: await acceptance.session() } : body);

/** Whether this vacancy accepts applications right now, as the server says. Any doubt means "not available". */
export async function fetchApplyContext(slug: string, language: Lang, acceptance?: AcceptanceOptions): Promise<ApplyContext> {
  const off: ApplyContext = { accepting: false, reason: 'disabled' };
  if (!BASE) return off;
  try {
    const { status, body } = await post(await withSession({ action: 'context', slug, language }, acceptance), 15_000);
    if (status !== 200 || body['ok'] !== true) return off;
    if (body['accepting'] !== true) return { accepting: false, reason: body['reason'] === 'closed' ? 'closed' : 'disabled' };
    const n = body['notice'] as Record<string, unknown> | undefined, siteKey = body['turnstile_site_key'], maxBytes = body['max_bytes'];
    if (!n || typeof n['id'] !== 'string' || typeof n['version'] !== 'string' || typeof n['content_sha256'] !== 'string' || typeof n['effective_from'] !== 'string' || typeof siteKey !== 'string' || !siteKey || typeof maxBytes !== 'number') return off;
    // The version the server will record must be the text this site shows, character for character.
    const published = findNotice(n['version'], language, acceptance?.notices);
    if (!published || (await noticeChecksum(published.body)) !== n['content_sha256']) return off;
    return { accepting: true, notice: { id: n['id'], version: n['version'], language, effectiveDate: published.effectiveDate }, siteKey, maxBytes };
  } catch { return off; }
}

function upload(url: string, file: File, onPercent: (percent: number) => void): Promise<boolean> {
  return new Promise((resolve) => {
    const xhr = new XMLHttpRequest();
    xhr.open('PUT', url);
    xhr.setRequestHeader('Content-Type', 'application/pdf');
    xhr.timeout = 10 * 60_000;
    xhr.upload.onprogress = (e) => { if (e.lengthComputable) onPercent(Math.min(99, Math.round((e.loaded / e.total) * 100))); };
    xhr.onload = () => resolve(xhr.status >= 200 && xhr.status < 300);
    xhr.onerror = xhr.ontimeout = xhr.onabort = () => resolve(false);
    xhr.send(file);
  });
}

const reasons: Record<string, FailureReason> = {
  closed: 'closed', disabled: 'disabled', notice_changed: 'noticeChanged', notice_unavailable: 'noticeChanged', cv_invalid: 'cvRejected', cv_missing: 'cvRejected',
  rate_limited: 'tooMany', bot_check_failed: 'verification',
};
const fail = (body: Record<string, unknown>): SubmissionResult => ({ ok: false, reason: reasons[String(body['code'])] ?? 'temporary' });
interface Attempt { id: string; token: string; expires: number; file: File }

/** One submitter per open form. It remembers an uploaded attempt, so a repeated submission after a connection problem
 *  completes the same application instead of starting a second one (the server answers a repeat with the first result). */
export function createSubmitter(context: () => ApplyContext | undefined, acceptance?: AcceptanceOptions): SubmitApplication {
  let attempt: Attempt | null = null;
  return async (s: ApplicationSubmission): Promise<SubmissionResult> => {
    const ctx = context();
    if (!ctx || !ctx.accepting) return { ok: false, reason: 'disabled' };
    try {
      s.onProgress?.('preparing', 0);
      if (!attempt || attempt.file !== s.cv || attempt.expires - Date.now() < 60_000) {
        attempt = null;
        if (!s.verificationToken) return { ok: false, reason: 'verification' };
        const started = await post(await withSession({ action: 'start', slug: s.slug, turnstile_token: s.verificationToken }, acceptance));
        const up = started.body['upload'] as Record<string, unknown> | undefined;
        if (started.status !== 200 || started.body['ok'] !== true || !up || typeof up['url'] !== 'string' || typeof started.body['attempt_id'] !== 'string' || typeof started.body['attempt_token'] !== 'string') return fail(started.body);
        // The upload address must be on the same backend as the endpoint; anything else is refused.
        if (!up['url'].startsWith(`${BASE}/storage/v1/object/upload/sign/`)) return { ok: false, reason: 'temporary' };
        s.onProgress?.('uploading', 0);
        if (!(await upload(up['url'], s.cv, (percent) => s.onProgress?.('uploading', percent)))) return { ok: false, reason: 'temporary' };
        attempt = { id: started.body['attempt_id'], token: started.body['attempt_token'], expires: Date.parse(String(started.body['expires_at'])) || Date.now() + 10 * 60_000, file: s.cv };
      }
      s.onProgress?.('finishing', 100);
      const v = s.values;
      const done = await post(await withSession({ action: 'finalize', attempt_id: attempt.id, attempt_token: attempt.token, language: s.language, notice_id: ctx.notice.id, recruitment_consent: true,
        talent_pool_consent: s.consents.futureOpportunities, cv_filename: s.cv.name,
        fields: { first_name: v.firstName, last_name: v.lastName, email: v.email, phone: v.phone, location: v.location, position: v.position, linkedin_url: v.linkedin || null, comments: v.comments || null } }, acceptance), 60_000);
      if (done.status === 200 && done.body['ok'] === true) { attempt = null; return { ok: true, reference: typeof done.body['reference'] === 'string' ? done.body['reference'] : null }; }
      // Kept only where repeating the same attempt can still succeed.
      if (!['temporary', 'rate_limited', 'notice_changed', 'notice_unavailable', 'consent_required', 'invalid'].includes(String(done.body['code']))) attempt = null;
      return fail(done.body);
    } catch { return { ok: false, reason: 'temporary' }; }   // the attempt, if any, is kept for the next try
  };
}
