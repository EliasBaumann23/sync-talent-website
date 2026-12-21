// Published versions of the recruitment Privacy Notice, exactly as approved. EMPTY until the approved bilingual text
// is supplied: no substitute text may ever be placed here. Each version is added once and never edited afterwards;
// a change of wording is a new version with its own effective date.
//
// How a version takes effect (both steps are needed, in this order):
//   1. add the approved text here, for each language, and publish the site;
//   2. register the same version in the database with the checksum printed by `bun scripts/careers/privacy-notice.ts`.
// The application form is offered only when the version the server names is present here with the same checksum, so a
// candidate always consents to the text they can actually read, and the consent record names that version.
import type { Lang, PrivacyNoticeContent } from './application';

export const publishedNotices: PrivacyNoticeContent[] = [];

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
