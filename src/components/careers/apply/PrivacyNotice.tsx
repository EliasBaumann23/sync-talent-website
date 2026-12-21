import type { Lang, PrivacyNoticeContent } from '@/lib/careers/application';
import { copy } from '@/lib/careers/application-copy';
import { TextContent } from '@/components/careers/Common';

// Shows a published, approved notice (src/lib/careers/privacy-notices.ts). Without one it states that no notice is in effect.
export function PrivacyNotice({ lang, notice }: { lang: Lang; notice: PrivacyNoticeContent | null }) {
  const t = copy[lang];
  return (
    <article lang={notice?.language ?? lang} data-testid={notice ? 'privacy-notice' : 'privacy-notice-pending'}>
      <h1 className="text-3xl md:text-4xl">{t.noticeHeading}</h1>
      {notice ? (
        <>
          <dl className="mt-5 flex flex-wrap gap-x-8 gap-y-1 text-sm text-ink-muted">
            <div className="flex gap-2"><dt>{t.noticeVersion}:</dt><dd>{notice.version}</dd></div>
            <div className="flex gap-2"><dt>{t.noticeEffective}:</dt><dd>{notice.effectiveDate}</dd></div>
          </dl>
          <div className="mt-8"><TextContent text={notice.body} /></div>
        </>
      ) : (
        <p role="status" className="mt-6 text-base text-navy">{t.noticePending}</p>
      )}
    </article>
  );
}
