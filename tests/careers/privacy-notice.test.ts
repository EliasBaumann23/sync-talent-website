import { describe, expect, it } from 'vitest';
import { findNotice, noticeChecksum, noticeInForce, preparedNotices, publishedNotices } from '@/lib/careers/privacy-notices';
import { noticeBlocks } from '@/components/careers/apply/PrivacyNotice';
import { copy } from '@/lib/careers/application-copy';

const SUMS: Record<string, string> = {
  en: '1fbfdee4d62175bf28d9dc36a2994279cb31a04bac9d866dc6ea5802214bf32f',
  es: '2e8dd0dd7a58e3eddbda0137428cde2cc125df77889f4ee88f4b997531de18e4',
};

describe('Privacy Notice ST-PRIVACY-CAREERS-v1.0 (published)', () => {
  it('only the approved version is published, in both languages, and nothing else is waiting', () => {
    expect(publishedNotices.map((n) => `${n.version}/${n.language}/${n.effectiveDate}`)).toEqual(['ST-PRIVACY-CAREERS-v1.0/en/2026-12-22', 'ST-PRIVACY-CAREERS-v1.0/es/2026-12-22']);
    expect(preparedNotices).toHaveLength(0);
  });
  it('the published wording is exactly the approved wording (checksum of each language)', async () => {
    for (const n of publishedNotices) expect(await noticeChecksum(n.body)).toBe(SUMS[n.language]);
  });
  it('it is the version in force from its effective date, in both languages, and not before', () => {
    expect(noticeInForce('en', new Date('2026-12-21T12:00:00Z'))).toBeNull();
    expect(noticeInForce('es', new Date('2026-12-22T12:00:00Z'))?.version).toBe('ST-PRIVACY-CAREERS-v1.0');
    expect(noticeInForce('en', new Date('2027-06-01T12:00:00Z'))?.language).toBe('en');
    expect(findNotice('ST-PRIVACY-CAREERS-v1.0', 'en')?.language).toBe('en');
    expect(findNotice('ACCEPTANCE-TEST-1', 'en')).toBeNull();
  });
  it('the layout marks lose no word: 17 sections and 8 subsections per language', () => {
    for (const n of publishedNotices) {
      const blocks = noticeBlocks(n.body);
      expect(blocks.filter((b) => b.kind === 'section')).toHaveLength(17);
      expect(blocks.filter((b) => b.kind === 'subsection')).toHaveLength(8);
      expect(blocks.filter((b) => b.kind === 'title')).toHaveLength(1);
      const shown = blocks.flatMap((b) => b.lines).join('').replace(/\s+/g, '');
      expect(shown).toBe(n.body.replace(/^(#{1,3} |- )/gm, '').replace(/\s+/g, ''));
    }
  });
  it('the form states, in the words of the notice, that consent is not a transfer authorization', () => {
    for (const n of publishedNotices) expect(n.body).toContain(copy[n.language].noticeTransfer);
  });
});
