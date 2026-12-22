// Published versions of the recruitment Privacy Notice, exactly as approved. No substitute text may ever be placed
// here. Each version is added once and never edited afterwards;
// a change of wording is a new version with its own effective date.
//
// How a version takes effect (both steps are needed, in this order):
//   1. add the approved text here, for each language, and publish the site;
//   2. register the same version in the database with the checksum printed by `bun scripts/careers/privacy-notice.ts`.
// The application form is offered only when the version the server names is present here with the same checksum, so a
// candidate always consents to the text they can actually read, and the consent record names that version.
import type { Lang, PrivacyNoticeContent } from './application';
import { NOTICE_V1_EN, NOTICE_V1_ES } from './privacy-notice-v1';

// ST-PRIVACY-CAREERS-v1.0: legal approval of both language versions confirmed by Elias on 22 Dec 2026; the simplified
// notice was declined for this release, so the full text is the only one. Effective date = the date of publication.
// The wording is in privacy-notice-v1.ts and is never edited.
const V1 = { version: 'ST-PRIVACY-CAREERS-v1.0', effectiveDate: '2026-12-22', purposes: [] };
export const publishedNotices: PrivacyNoticeContent[] = [
  { ...V1, language: 'en', body: NOTICE_V1_EN },
  { ...V1, language: 'es', body: NOTICE_V1_ES },
];

// Texts prepared but not yet approved for publication. Nothing reads this list except the checksum script and the
// tests: the public page and the application form use publishedNotices only.
export const preparedNotices: Omit<PrivacyNoticeContent, 'effectiveDate'>[] = [];

// NOT a Privacy Notice. Fictional placeholder for the technical acceptance run with fictional data only. It is shown
// nowhere on the public site: only the signed-in Admin acceptance page uses it, and the application service refuses it
// for every real vacancy. It is registered in the database with an effective date far in the past, so that any real
// version takes precedence at once.
export const ACCEPTANCE_NOTICE_VERSION = 'ACCEPTANCE-TEST-1';
export const acceptanceNotices: PrivacyNoticeContent[] = [
  { version: ACCEPTANCE_NOTICE_VERSION, language: 'en', effectiveDate: '2000-01-01', purposes: [], body: 'FICTIONAL TEST NOTICE. This is not a Privacy Notice. It exists only for technical acceptance tests with fictional data and is never shown to candidates.' },
  { version: ACCEPTANCE_NOTICE_VERSION, language: 'es', effectiveDate: '2000-01-01', purposes: [], body: 'AVISO DE PRUEBA FICTICIO. Este texto no es un Aviso de Privacidad. Existe únicamente para pruebas técnicas de aceptación con datos ficticios y nunca se muestra a candidatos.' },
];

export async function noticeChecksum(body: string): Promise<string> {
  const digest = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(body));
  return Array.from(new Uint8Array(digest), (b) => b.toString(16).padStart(2, '0')).join('');
}
export function findNotice(version: string, language: Lang, notices: readonly PrivacyNoticeContent[] = publishedNotices): PrivacyNoticeContent | null {
  return notices.find((n) => n.version === version && n.language === language) ?? null;
}
/** The version in force for a language: the latest whose effective date has arrived. */
export function noticeInForce(language: Lang, now: Date = new Date(), notices: readonly PrivacyNoticeContent[] = publishedNotices): PrivacyNoticeContent | null {
  const today = now.toISOString().slice(0, 10);
  return notices.filter((n) => n.language === language && n.effectiveDate <= today).sort((a, b) => b.effectiveDate.localeCompare(a.effectiveDate) || b.version.localeCompare(a.version))[0] ?? null;
}
