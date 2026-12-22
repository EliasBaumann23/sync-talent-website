// Transactional email: the candidate's confirmation and the team's notification. One queue row per application and
// kind (the database refuses a second one), so an email is never queued twice; each send carries the row's id as the
// provider's idempotency key, so a repeated send of the same row is not delivered twice. An email that fails never
// affects the application: the row is retried a bounded number of times with growing pauses and then given up.
// The queue holds no address and no text. Team emails carry no candidate details and no attachment.
// Sending needs five settings (emailSetup). When they are missing or unusable, the email process is a FAILED run with
// its reason in the run register, never a success: the queue is kept as it is (no attempt is used up, nothing is given
// up) and is sent once the settings are corrected. "sent" means: accepted by the provider, with its message id.
// Whether the provider delivered it is a separate fact (emailEvents); whether it reached an inbox is not known here.
import { lockedRun, type RunDeps, type RunResult } from './housekeeping.ts';
import type { Db } from './ports.ts';

export type Kind = 'candidate_confirmation' | 'team_notification';
export interface Message { to: string; from: string; replyTo: string | null; subject: string; text: string; html: string; idempotencyKey: string }
export type SendResult = { ok: true; id: string | null } | { ok: false; code: string; retryable: boolean };
export interface Mailer { send(m: Message): Promise<SendResult> }
export interface EmailConfig { from: string; replyTo: string | null; teamTo: string; siteUrl: string }   // siteUrl: https origin of the public site and the portal
/** Why nothing can be sent: nothing set at all, or something set that cannot be used (names only, never values). */
export interface EmailProblem { code: 'email_not_configured' | 'email_config_invalid'; invalid: string[] }
export interface EmailDeps extends RunDeps { mailer: Mailer | null; email: EmailConfig | null; emailProblem?: EmailProblem | null; emailEvents?: ((providerId: string) => Promise<string | null>) | null }

const ADDRESS = /^(?:[^<>@\r\n]{1,80} <[^\s<>@]+@[^\s<>@]+\.[^\s<>@]{2,}>|[^\s<>@]+@[^\s<>@]+\.[^\s<>@]{2,})$/;
/** The email settings, normalized (surrounding white space and line breaks removed, trailing "/" of the site address
 *  removed) and checked strictly. Usable only when all are valid; the reply address alone is optional. */
export function emailSetup(v: { apiKey: string; from: string; replyTo: string; teamTo: string; siteUrl: string }): { config: EmailConfig | null; apiKey: string; problem: EmailProblem | null } {
  const apiKey = v.apiKey.trim(), from = v.from.trim(), replyTo = v.replyTo.trim(), teamTo = v.teamTo.trim(), siteUrl = v.siteUrl.trim().replace(/\/+$/, '');
  if (!apiKey && !from && !replyTo && !teamTo && !siteUrl) return { config: null, apiKey: '', problem: { code: 'email_not_configured', invalid: [] } };
  const invalid = [...(/^[A-Za-z0-9_-]{20,200}$/.test(apiKey) ? [] : ['CAREERS_RESEND_API_KEY']), ...(ADDRESS.test(from) ? [] : ['CAREERS_EMAIL_FROM']), ...(!replyTo || ADDRESS.test(replyTo) ? [] : ['CAREERS_EMAIL_REPLY_TO']),
    ...(ADDRESS.test(teamTo) ? [] : ['CAREERS_TEAM_EMAIL']), ...(/^https:\/\/[a-z0-9.-]+$/.test(siteUrl) ? [] : ['CAREERS_SITE_URL'])];
  return invalid.length ? { config: null, apiKey: '', problem: { code: 'email_config_invalid', invalid } } : { config: { from, replyTo: replyTo || null, teamTo, siteUrl }, apiKey, problem: null };
}

export const MAX_EMAIL_ATTEMPTS = 8;                    // the database's own ceiling is 12
export const EMAIL_GIVE_UP_MS = 3 * 24 * 3600_000;      // an email not sent within three days is not sent at all
export const SEND_LOCK_MS = 5 * 60_000;
const T = 'careers_email_outbox';
const iso = (ms: number) => new Date(ms).toISOString();
const esc = (v: string) => v.replace(/[&<>"']/g, (c) => `&#${c.charCodeAt(0)};`);
const oneLine = (v: string, max: number) => v.replace(/[\u0000-\u001f\u007f\u2028\u2029]+/g, ' ').trim().slice(0, max);
/** Pause before attempt n+1: 15 min, 30 min, 1 h, ... at most 12 h. */
export const retryDelayMs = (attempts: number) => Math.min(12 * 60, 15 * 2 ** Math.max(0, attempts - 1)) * 60_000;

export interface EmailFacts { firstName: string; title: string; reference: string; applicationId: string }
/** Wording is provisional until approved with the Privacy Notice. Says "received": never that the CV was checked or accepted. */
export function renderEmail(kind: Kind, lang: 'en' | 'es', f: EmailFacts, cfg: EmailConfig): { subject: string; text: string; html: string } {
  const title = oneLine(f.title, 200), name = oneLine(f.firstName, 100), ref = oneLine(f.reference, 40);
  const site = cfg.siteUrl.replace(/\/+$/, ''), privacy = `${site}/careers/privacy`;
  const footer = 'SYNC TALENT · CAIRE BAUMANN TI MX · Vía Atlixcáyotl 6518, 72830 Lomas de Angelópolis, San Andrés Cholula, Puebla, México';
  let subject: string, lines: string[], link: { label: string; url: string } | null = null;
  if (kind === 'team_notification') {
    subject = `New application received: ${title} (${ref})`;
    link = { label: 'Open the application in the recruitment portal', url: `${site}/admin/applications/${f.applicationId}` };
    lines = [`A new application was received for the position "${title}".`, `Reference: ${ref}`, 'Sign in to the recruitment portal to review it. This message contains no candidate details and no attachment.'];
  } else if (lang === 'es') {
    subject = `Recibimos tu postulación: ${title}`;
    link = { label: 'Aviso de Privacidad', url: privacy };
    lines = [`Hola ${name}:`, `Gracias por tu postulación a la posición "${title}". La hemos recibido correctamente.`, `Referencia de tu postulación: ${ref}`,
      'Nuestro equipo revisará tu perfil y se pondrá en contacto contigo si avanza en el proceso.',
      'Tu información personal se trata de forma confidencial y se procesa de conformidad con nuestro Aviso de Privacidad.'];
  } else {
    subject = `We received your application: ${title}`;
    link = { label: 'Privacy Notice', url: privacy };
    lines = [`Dear ${name},`, `Thank you for your application for the position "${title}". We have received it.`, `Your application reference: ${ref}`,
      'Our team will review your profile and contact you if it progresses in the process.',
      'Your personal information is treated confidentially and processed in accordance with our Privacy Notice.'];
  }
  const text = [...lines, ...(link ? [`${link.label}: ${link.url}`] : []), '', footer].join('\n\n').replace(/\n{3,}/g, '\n\n');
  const html = `<!doctype html><html lang="${kind === 'team_notification' ? 'en' : lang}"><body style="margin:0;padding:24px;background:#ffffff;color:#0b1f3a;font-family:Arial,Helvetica,sans-serif;font-size:15px;line-height:1.6">`
    + `<div style="max-width:560px;margin:0 auto">${lines.map((l) => `<p style="margin:0 0 16px">${esc(l)}</p>`).join('')}`
    + (link ? `<p style="margin:0 0 16px"><a href="${esc(link.url)}" style="color:#0b1f3a">${esc(link.label)}</a></p>` : '')
    + `<p style="margin:32px 0 0;padding-top:16px;border-top:1px solid #d9dee5;color:#5b6676;font-size:12px">${esc(footer)}</p></div></body></html>`;
  return { subject: oneLine(subject, 250), text, html };
}

/** Queues both emails of one application. Existing rows are left as they are. */
export async function enqueueEmails(db: Db, applicationId: string, language: string): Promise<void> {
  const lang = language === 'es' ? 'es' : 'en';
  await db.insert(T, [{ application_id: applicationId, kind: 'candidate_confirmation', language: lang }, { application_id: applicationId, kind: 'team_notification', language: 'en' }], 'application_id,kind');
}
/** After a submission: best effort. The email run queues whatever this call may have missed. */
export async function enqueueForReference(db: Db, reference: string): Promise<void> {
  if (!/^APP-\d{4}-[0-9A-F]{10}$/.test(reference)) return;
  const app = (await db.select<{ id: string; language: string }>('careers_applications', `select=id,language&reference=eq.${reference}&anonymized_at=is.null`))[0];
  if (app) await enqueueEmails(db, app.id, app.language);
}

interface Row { id: string; application_id: string; kind: Kind; language: string; status: string; attempts: number }
interface AppFacts { id: string; reference: string; language: string; anonymized_at: string | null; submitted_first_name: string | null; submitted_email: string | null; job: { title: string } | null }

export function sendDueEmails(d: EmailDeps, batch = 20): Promise<RunResult> {
  return lockedRun(d, 'email_retry', 150, async (alive) => {
    const now = d.nowMs(); let processed = 0, failed = 0, given_up = 0;
    // Queue what a submission could not queue itself (recent web applications without both rows).
    const recent = await d.db.select<{ id: string; language: string; emails: Array<{ kind: string }> }>('careers_applications',
      `select=id,language,emails:careers_email_outbox(kind)&source=eq.web_form&anonymized_at=is.null&submitted_at=gt.${iso(now - EMAIL_GIVE_UP_MS)}&order=submitted_at.asc&limit=200`);
    for (const a of recent) if ((a.emails ?? []).length < 2) await enqueueEmails(d.db, a.id, a.language);
    // Not configured, or configured wrongly: a FAILED run with its reason. The queue is left exactly as it is: no
    // attempt is used up and nothing is given up, so every queued email is sent once the settings are corrected.
    if (!d.mailer || !d.email) {
      const p = d.emailProblem ?? { code: 'email_not_configured' as const, invalid: [] }, waiting = (await d.db.select(T, 'select=id&status=in.(pending,failed)&limit=1000')).length;
      d.log('email_unavailable', { problem: p.code, settings: p.invalid.join(','), waiting });
      return { processed: 0, failed: 1, given_up: 0, waiting, configured: false, error_code: p.code, invalid_settings: p.invalid };
    }
    // Give up on what is too old to be useful.
    given_up += await d.db.update(T, `status=in.(pending,failed)&created_at=lt.${iso(now - EMAIL_GIVE_UP_MS)}`, { status: 'dead', last_error_code: 'stale' });
    const due = await d.db.select<Row>(T, `select=id,application_id,kind,language,status,attempts&or=(and(status.in.(pending,failed),next_attempt_at.lte.${iso(now)}),and(status.eq.sending,locked_until.lt.${iso(now)}))&order=created_at.asc&limit=${batch}`);
    for (const row of due) {
      if (!(await alive())) break;
      if (row.attempts >= MAX_EMAIL_ATTEMPTS) { given_up += await d.db.update(T, `id=eq.${row.id}&attempts=eq.${row.attempts}`, { status: 'dead', last_error_code: 'attempts_exhausted', locked_until: null }); continue; }
      // Claim: only one sender can move this row from the state it was seen in.
      if ((await d.db.update(T, `id=eq.${row.id}&status=eq.${row.status}&attempts=eq.${row.attempts}`, { status: 'sending', attempts: row.attempts + 1, locked_until: iso(d.nowMs() + SEND_LOCK_MS) })) !== 1) continue;
      const done = (patch: Record<string, unknown>) => d.db.update(T, `id=eq.${row.id}&status=eq.sending`, { locked_until: null, ...patch });
      try {
        const app = (await d.db.select<AppFacts>('careers_applications', `select=id,reference,language,anonymized_at,submitted_first_name,submitted_email,job:careers_jobs(title)&id=eq.${row.application_id}`))[0];
        const to = row.kind === 'team_notification' ? d.email.teamTo : app?.submitted_email ?? '';
        if (!app || app.anonymized_at || !to) { await done({ status: 'dead', last_error_code: 'erased' }); given_up += 1; continue; }
        const body = renderEmail(row.kind, row.language === 'es' ? 'es' : 'en', { firstName: app.submitted_first_name ?? '', title: app.job?.title ?? '', reference: app.reference, applicationId: app.id }, d.email);
        const r = await d.mailer.send({ to, from: d.email.from, replyTo: d.email.replyTo, ...body, idempotencyKey: `careers-email-${row.id}` });
        if (r.ok) { await done({ status: 'sent', sent_at: iso(d.nowMs()), provider_message_id: r.id ? r.id.slice(0, 200) : null, last_error_code: null }); processed += 1; continue; }
        const last = !r.retryable || row.attempts + 1 >= MAX_EMAIL_ATTEMPTS;
        await done({ status: last ? 'dead' : 'failed', last_error_code: r.code.slice(0, 100), next_attempt_at: iso(d.nowMs() + retryDelayMs(row.attempts + 1)) });
        failed += 1; if (last) given_up += 1;
        d.log('email_failed', { email: row.id, kind: row.kind, code: r.code.slice(0, 40), final: last });
      } catch {
        await done({ status: 'failed', last_error_code: 'send_error', next_attempt_at: iso(d.nowMs() + retryDelayMs(row.attempts + 1)) }).catch(() => undefined);   // otherwise the claim lapses by itself
        failed += 1;
      }
    }
    // A run in which a send failed is recorded as failed, with the reason; the rows themselves carry the provider's code.
    return { processed, failed, given_up, configured: true, ...(failed ? { error_code: 'email_send_failed' } : {}) };
  });
}

/** Operator report, read-only: what the provider says became of the emails it accepted in the last three days
 *  (its last event per message: delivered, bounced, ...). Counts only. "not_permitted": the provider key may send but
 *  not read. This is the provider's delivery event, not proof that a person received the message. */
export async function emailEvents(d: EmailDeps, limit = 20): Promise<{ accepted: number; checked: number; events: Record<string, number>; provider: 'read' | 'not_permitted' | 'not_configured' | 'unreachable' }> {
  const rows = await d.db.select<{ provider_message_id: string | null }>(T, `select=provider_message_id&status=eq.sent&sent_at=gt.${iso(d.nowMs() - EMAIL_GIVE_UP_MS)}&order=sent_at.desc&limit=${limit}`);
  const events: Record<string, number> = {}; let checked = 0;
  if (!d.emailEvents) return { accepted: rows.length, checked, events, provider: 'not_configured' };
  for (const r of rows) {
    if (!r.provider_message_id) { events['no_provider_id'] = (events['no_provider_id'] ?? 0) + 1; continue; }
    let ev: string | null; try { ev = await d.emailEvents(r.provider_message_id); } catch (e) { return { accepted: rows.length, checked, events, provider: e instanceof Error && e.message === 'not_permitted' ? 'not_permitted' : 'unreachable' }; }
    const name = ev && /^[a-z_]{1,40}$/.test(ev) ? ev : 'unknown'; events[name] = (events[name] ?? 0) + 1; checked += 1;
  }
  return { accepted: rows.length, checked, events, provider: 'read' };
}
/** The provider's last event for one accepted message. Throws "not_permitted" when the key may not read. */
export function resendEvents(apiKey: string, fetchFn: typeof fetch = fetch, timeoutMs = 10_000, pauseMs = 600): (providerId: string) => Promise<string | null> {
  return async (id) => {
    if (!/^[A-Za-z0-9-]{8,80}$/.test(id)) return null;
    await new Promise((r) => setTimeout(r, pauseMs));   // the provider allows two requests a second
    const res = await fetchFn(`https://api.resend.com/emails/${id}`, { signal: AbortSignal.timeout(timeoutMs), headers: { Authorization: `Bearer ${apiKey}` } });
    if (res.status === 401 || res.status === 403) { await res.body?.cancel(); throw new Error('not_permitted'); }
    if (!res.ok) { await res.body?.cancel(); if (res.status === 404) return null; throw new Error('unreachable'); }
    const j = await res.json().catch(() => null); return typeof j?.last_event === 'string' ? j.last_event : null;
  };
}

/** Resend, over its HTTPS API. The key never leaves this function; nothing but the status is logged. */
export function resendMailer(apiKey: string, fetchFn: typeof fetch = fetch, timeoutMs = 15_000): Mailer {
  return {
    async send(m) {
      let res: Response;
      try {
        res = await fetchFn('https://api.resend.com/emails', { method: 'POST', signal: AbortSignal.timeout(timeoutMs),
          headers: { Authorization: `Bearer ${apiKey}`, 'Content-Type': 'application/json', 'Idempotency-Key': m.idempotencyKey },
          body: JSON.stringify({ from: m.from, to: [m.to], subject: m.subject, text: m.text, html: m.html, ...(m.replyTo ? { reply_to: m.replyTo } : {}) }) });
      } catch { return { ok: false, code: 'unreachable', retryable: true }; }
      if (res.ok) { let id: string | null = null; try { const j = await res.json(); id = typeof j?.id === 'string' ? j.id : null; } catch { /* sent; the id is optional */ } return { ok: true, id }; }
      await res.body?.cancel();
      return { ok: false, code: `provider_${res.status}`, retryable: res.status === 409 || res.status === 429 || res.status >= 500 };
    },
  };
}
