// Server-side copy of the field rules in src/lib/careers/application.ts (the browser's checks are a convenience only).
// tests/careers/apply/integration.ts runs both implementations on the same samples to keep them in step.
export interface Fields { first_name: string; last_name: string; email: string; phone: string; location: string; position: string; linkedin_url: string | null; comments: string | null }
export const fieldLimits = { first_name: 100, last_name: 100, email: 254, phone: 40, location: 160, position: 160, linkedin_url: 300, comments: 2000 } as const;
const len = (v: string) => Array.from(v).length;
export const validName = (v: string) => /\p{L}/u.test(v) && !/[\p{Cc}<>]/u.test(v);
export const validEmail = (v: string) => /^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/.test(v);
export function validPhone(v: string): boolean {
  if (!/^\+?[\d\s().\-/]+(?:\s*(?:ext\.?|x)\s*\d{1,6})?$/i.test(v)) return false;
  const digits = v.replace(/\D/g, '').length;
  return digits >= 7 && digits <= 20;
}
export function validLinkedIn(v: string): boolean {
  if (/\s/.test(v)) return false;
  try {
    const u = new URL(v); const h = u.hostname.toLowerCase();
    return u.protocol === 'https:' && !u.username && !u.password && (h === 'linkedin.com' || h.endsWith('.linkedin.com')) && /^\/(in|pub)\/[^/]+/.test(u.pathname);
  } catch { return false; }
}
/** Returns the cleaned fields, or the names of the fields that are wrong. Nothing but plain text is accepted. */
export function validateFields(input: unknown): { ok: true; fields: Fields } | { ok: false; fields: string[] } {
  const src = (input && typeof input === 'object' ? input : {}) as Record<string, unknown>;
  const out: Record<string, string | null> = {}; const bad: string[] = [];
  for (const key of Object.keys(fieldLimits) as Array<keyof typeof fieldLimits>) {
    const raw = src[key]; const optional = key === 'linkedin_url' || key === 'comments';
    if (raw === undefined || raw === null || raw === '') { if (optional) out[key] = null; else bad.push(key); continue; }
    if (typeof raw !== 'string') { bad.push(key); continue; }
    const v = raw.trim();
    if (!v) { if (optional) out[key] = null; else bad.push(key); continue; }
    if (len(v) > fieldLimits[key] || /\u0000/.test(v)) { bad.push(key); continue; }
    out[key] = v;
  }
  const s = (k: string) => out[k] as string;
  if (out['first_name'] && !validName(s('first_name'))) bad.push('first_name');
  if (out['last_name'] && !validName(s('last_name'))) bad.push('last_name');
  if (out['email'] && !validEmail(s('email'))) bad.push('email');
  if (out['phone'] && !validPhone(s('phone'))) bad.push('phone');
  if (out['linkedin_url'] && !validLinkedIn(s('linkedin_url'))) bad.push('linkedin_url');
  return bad.length ? { ok: false, fields: [...new Set(bad)] } : { ok: true, fields: out as unknown as Fields };
}
/** The name shown to recruiters: no folders, no control characters, always ".pdf", never empty. Not used for storage. */
export function sanitizeFilename(name: unknown): string {
  let v = typeof name === 'string' ? name.normalize('NFC') : '';
  v = (v.split(/[\\/]/).pop() ?? '').replace(/[\p{Cc}\p{Cf}<>:"|?*]/gu, '').replace(/\s+/g, ' ').trim().replace(/^\.+/, '');
  v = v.replace(/\.pdf$/i, '').slice(0, 200).trim();
  return `${v || 'cv'}.pdf`;
}
const ascii = (bytes: Uint8Array) => { let s = ''; for (const b of bytes) s += String.fromCharCode(b); return s; };
/** First gate only: size and the PDF frame. Says nothing about safety; the two security checks follow separately. */
export function basicPdfCheck(bytes: Uint8Array, maxBytes: number): 'ok' | 'empty' | 'too_large' | 'not_pdf' {
  if (bytes.length === 0) return 'empty';
  if (bytes.length > maxBytes) return 'too_large';
  if (!ascii(bytes.subarray(0, 1024)).includes('%PDF-')) return 'not_pdf';
  if (!ascii(bytes.subarray(Math.max(0, bytes.length - 2048))).includes('%%EOF')) return 'not_pdf';
  return 'ok';
}
