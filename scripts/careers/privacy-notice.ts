// Prints, for every published Privacy Notice version, its checksum and the statement that registers it in the database.
// Nothing is executed. The statement is run only with Elias's authorization, after the site carrying the text is live.
//   bun scripts/careers/privacy-notice.ts [site origin, default https://sync-talent.io]
import { noticeChecksum, preparedNotices, publishedNotices } from '../../src/lib/careers/privacy-notices';

const site = (process.argv[2] ?? 'https://sync-talent.io').replace(/\/+$/, '');
if (!publishedNotices.length) console.log('No Privacy Notice version is published in src/lib/careers/privacy-notices.ts yet.');
for (const n of publishedNotices) {
  if (!/^[A-Za-z0-9._-]{1,40}$/.test(n.version) || !/^\d{4}-\d\d-\d\d$/.test(n.effectiveDate)) throw new Error(`Invalid version or date: ${n.version} ${n.effectiveDate}`);
  const sum = await noticeChecksum(n.body);
  console.log(`-- ${n.version} (${n.language}), effective ${n.effectiveDate}, ${n.body.length} characters, SHA-256 ${sum}`);
  console.log(`INSERT INTO public.careers_privacy_notices (version, language, effective_from, content_sha256, public_url) VALUES ('${n.version}', '${n.language}', '${n.effectiveDate}T06:00:00Z', '${sum}', '${site}/careers/privacy');`);
}

for (const n of preparedNotices) console.log(`-- PREPARED, NOT PUBLISHED: ${n.version} (${n.language}), ${n.body.length} characters, SHA-256 ${await noticeChecksum(n.body)}`);
