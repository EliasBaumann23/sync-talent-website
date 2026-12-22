// The notice of an erasure made while the backup store could not record it (erasure.ts, step 0). Purpose: such an
// erasure must exist somewhere OUTSIDE the database and OUTSIDE the backup store before it runs, so that the loss of
// the database during the outage cannot bring the erased person back. The only other system this project has is
// email: one message to the team mailbox, identifiers only, sent directly (the email queue lives in the database).
// Its last line is machine-readable; a recovery reads every such line and applies it like an erasure record
// (scripts/careers/backup-tool.ts, "ledger"). The line has fixed-width fields and no spaces, so a line that an email
// program wrapped, indented or quoted is still read: white space and quote marks are removed before parsing.
//   ERASURE-NOTICE-v1:<application id|none>:<candidate id|none>:<scope>:<reason>:<time in ms, 13 digits>:END
// Limits, stated plainly: "accepted by the provider" is not "arrived in the mailbox", and nothing here can prove that
// the mailbox still holds the message at the time of a recovery. The recovery therefore asks for an explicit statement.
import type { EmailConfig, Mailer } from './email.ts';
import type { ErasureNotice, ErasureRecord } from './erasure.ts';

const ID = '[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}';
const LINE = new RegExp(`ERASURE-NOTICE-v1:(${ID}|none):(${ID}|none):(anonymized|full):(retention|data_request|consent_withdrawal|manual):(\\d{13}):END`, 'g');
export interface NoticeEntry { application_id: string | null; candidate_id: string | null; scope: 'anonymized' | 'full'; reason: string; erased_at: string }
const names = (e: { application_id: string | null; candidate_id: string | null; scope: string }) => (e.scope === 'full' ? !!e.candidate_id : e.scope === 'anonymized' && !!e.application_id);

export function noticeLine(e: ErasureRecord): string {
  const at = Date.parse(e.erased_at);
  const line = `ERASURE-NOTICE-v1:${e.application_id ?? 'none'}:${e.candidate_id ?? 'none'}:${e.scope}:${e.reason}:${String(at).padStart(13, '0')}:END`;
  if (!Number.isFinite(at) || parseNotices(line).length !== 1) throw new Error('erasure notice without identifier');
  return line;
}
/** Every notice in a text (saved messages, in any order, with anything around them), one entry per erasure. Throws
 *  when a notice is damaged or names nothing: a notice that cannot be read must stop a recovery, never be skipped. */
export function parseNotices(text: string): NoticeEntry[] {
  // Removed before reading: quoted-printable line joins, white space, and the quote marks of a forwarded message.
  const flat = text.replace(/=\r?\n/g, '').replace(/[\s>|]+/g, ''), found = [...flat.matchAll(LINE)], out = new Map<string, NoticeEntry>();
  if ((flat.match(/ERASURE-NOTICE/g) ?? []).length !== found.length) throw new Error('an erasure notice in the file is damaged or incomplete');
  for (const m of found) {
    const e: NoticeEntry = { application_id: m[1] === 'none' ? null : m[1]!, candidate_id: m[2] === 'none' ? null : m[2]!, scope: m[3] as 'anonymized' | 'full', reason: m[4]!, erased_at: new Date(Number(m[5])).toISOString() };
    if (!names(e)) throw new Error('an erasure notice names nothing to erase');
    out.set(`${e.scope}|${e.scope === 'full' ? e.candidate_id : e.application_id}`, e);
  }
  return [...out.values()];
}

const esc = (v: string) => v.replace(/[&<>"']/g, (c) => `&#${c.charCodeAt(0)};`);
/** true only when the provider accepted the message. The same erasure is not delivered twice within the provider's idempotency period. */
export function erasureNotice(mailer: Mailer | null, cfg: EmailConfig | null): ErasureNotice | null {
  if (!mailer || !cfg) return null;
  return { async send(e: ErasureRecord) {
    const line = noticeLine(e), what = e.application_id ? `application ${e.application_id}` : `candidate record ${e.candidate_id}`;
    const lines = ['An erasure was carried out in the recruitment system while the backup store could not record it. An Admin confirmed this explicitly.',
      `Erased: ${what}. Time: ${e.erased_at}. This message contains identifiers only, no candidate details.`,
      'The erasure is not complete yet. The system writes the missing record to the backup store by itself as soon as the store answers; the recruitment portal shows when that has happened.',
      'KEEP THIS MESSAGE. If the recruitment database ever has to be recovered from a backup, every message of this kind must be given to the recovery tool. Otherwise the erased data could return.'];
    const r = await mailer.send({ to: cfg.teamTo, from: cfg.from, replyTo: cfg.replyTo, subject: `Careers: erasure without backup record, keep this message (${what})`, text: [...lines, line].join('\n\n'),
      html: `<!doctype html><html lang="en"><body style="margin:0;padding:24px;background:#ffffff;color:#0b1f3a;font-family:Arial,Helvetica,sans-serif;font-size:15px;line-height:1.6"><div style="max-width:640px;margin:0 auto">${lines.map((l) => `<p style="margin:0 0 16px">${esc(l)}</p>`).join('')}<p style="margin:0 0 16px;font-family:monospace;font-size:12px;word-break:break-all">${esc(line)}</p></div></body></html>`,
      idempotencyKey: `careers-erasure-notice-${e.scope}-${e.application_id ?? e.candidate_id}` });
    return r.ok;
  } };
}
