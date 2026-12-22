import { describe, expect, it } from 'vitest';
import { findNotice, noticeChecksum, noticeInForce, preparedNotices, publishedNotices } from '@/lib/careers/privacy-notices';
import { noticeBlocks } from '@/components/careers/apply/PrivacyNotice';
import { copy } from '@/lib/careers/application-copy';

const SUMS: Record<string, string> = {
  en: '1fbfdee4d62175bf28d9dc36a2994279cb31a04bac9d866dc6ea5802214bf32f',
  es: '2e8dd0dd7a58e3eddbda0137428cde2cc125df77889f4ee88f4b997531de18e4',
};

describe('Privacy Notice ST-PRIVACY-CAREERS-v1.0 (prepared, not published)', () => {
  it('nothing is published: the page shows no notice and the form cannot open', () => {
    expect(publishedNotices).toHaveLength(0);
    expect(noticeInForce('en')).toBeNull();
    expect(noticeInForce('es')).toBeNull();
  });
  it('the prepared wording is exactly the supplied wording (checksum of each language)', async () => {
    expect(preparedNotices.map((n) => `${n.version}/${n.language}`)).toEqual(['ST-PRIVACY-CAREERS-v1.0/en', 'ST-PRIVACY-CAREERS-v1.0/es']);
    for (const n of preparedNotices) expect(await noticeChecksum(n.body)).toBe(SUMS[n.language]);
  });
  it('once published with a date it is the version in force from that date, in both languages', () => {
    const published = preparedNotices.map((n) => ({ ...n, effectiveDate: '2027-02-01' }));
    expect(noticeInForce('en', new Date('2027-01-31T12:00:00Z'), published)).toBeNull();
    expect(noticeInForce('es', new Date('2027-02-01T12:00:00Z'), published)?.version).toBe('ST-PRIVACY-CAREERS-v1.0');
    expect(findNotice('ST-PRIVACY-CAREERS-v1.0', 'en', published)?.language).toBe('en');
  });
  it('the layout marks lose no word: 17 sections and 8 subsections per language', () => {
    for (const n of preparedNotices) {
      const blocks = noticeBlocks(n.body);
      expect(blocks.filter((b) => b.kind === 'section')).toHaveLength(17);
      expect(blocks.filter((b) => b.kind === 'subsection')).toHaveLength(8);
      expect(blocks.filter((b) => b.kind === 'title')).toHaveLength(1);
      const shown = blocks.flatMap((b) => b.lines).join('').replace(/\s+/g, '');
      expect(shown).toBe(n.body.replace(/^(#{1,3} |- )/gm, '').replace(/\s+/g, ''));
    }
  });
  it('the form states, in the words of the notice, that consent is not a transfer authorization', () => {
    for (const n of preparedNotices) expect(n.body).toContain(copy[n.language].noticeTransfer);
  });
});
