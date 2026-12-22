import type { Lang, PrivacyNoticeContent } from '@/lib/careers/application';
import { copy } from '@/lib/careers/application-copy';

// The notice text carries layout marks only ('# ' title, '## ' section, '### ' subsection, '- ' list item, blank line
// between blocks); every word is shown exactly as stored.
export function noticeBlocks(body: string): Array<{ kind: 'title' | 'section' | 'subsection' | 'list' | 'text'; lines: string[] }> {
  return body.split(/\n\s*\n/).filter((b) => b.trim()).map((block) => {
    const lines = block.split('\n');
    if (lines.every((l) => l.startsWith('- '))) return { kind: 'list' as const, lines: lines.map((l) => l.slice(2)) };
    const first = lines[0] ?? '';
    if (lines.length === 1 && first.startsWith('### ')) return { kind: 'subsection' as const, lines: [first.slice(4)] };
    if (lines.length === 1 && first.startsWith('## ')) return { kind: 'section' as const, lines: [first.slice(3)] };
    if (lines.length === 1 && first.startsWith('# ')) return { kind: 'title' as const, lines: [first.slice(2)] };
    return { kind: 'text' as const, lines };
  });
}
function NoticeBody({ body }: { body: string }) {
  return (
    <div className="space-y-4 leading-relaxed text-muted-foreground">
      {noticeBlocks(body).map((b, i) =>
        b.kind === 'list' ? <ul key={i} className="list-disc space-y-1 pl-6">{b.lines.map((l, j) => <li key={j}>{l}</li>)}</ul>
        : b.kind === 'title' ? <p key={i} className="text-lg font-medium text-navy">{b.lines[0]}</p>
        : b.kind === 'section' ? <h2 key={i} className="pt-6 text-2xl text-navy">{b.lines[0]}</h2>
        : b.kind === 'subsection' ? <h3 key={i} className="pt-2 text-lg text-navy">{b.lines[0]}</h3>
        : <p key={i} className="break-words">{b.lines.map((l, j) => <span key={j}>{j > 0 && <br />}{l}</span>)}</p>)}
    </div>
  );
}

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
          <div className="mt-8"><NoticeBody body={notice.body} /></div>
        </>
      ) : (
        <p role="status" className="mt-6 text-base text-navy">{t.noticePending}</p>
      )}
    </article>
  );
}
