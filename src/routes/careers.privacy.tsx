import { createFileRoute, ClientOnly, Link } from '@tanstack/react-router';
import { useState } from 'react';
import { browserLanguages, initialLanguage, type Lang } from '@/lib/careers/application';
import { copy } from '@/lib/careers/application-copy';
import { SiteLayout } from '@/components/site/SiteLayout';
import { Loading } from '@/components/careers/Common';
import { LanguageSwitch } from '@/components/careers/apply/ApplyShell';
import { PrivacyNotice } from '@/components/careers/apply/PrivacyNotice';
import { noticeInForce } from '@/lib/careers/privacy-notices';
import { pageHead } from '@/lib/seo';

export const Route = createFileRoute('/careers/privacy')({
  head: () => {
    const h = pageHead({ path: '/careers/privacy', title: 'Recruitment Privacy Notice | Sync Talent', description: 'Privacy Notice for recruitment processes at Sync Talent.' });
    return { ...h, meta: [...h.meta, { name: 'robots', content: 'noindex,nofollow' }] };
  },
  component: Page,
});

function Page() {
  return (
    <SiteLayout>
      <ClientOnly fallback={<Loading />}>
        <Notice />
      </ClientOnly>
    </SiteLayout>
  );
}

// Shows the published version in force for the chosen language. Until an approved text is published, none is shown.
function Notice() {
  const [lang, setLang] = useState<Lang>(() => initialLanguage([], browserLanguages()));
  return (
    <div lang={lang} className="container-x py-12 md:py-16">
      <div className="mx-auto max-w-3xl">
        <div className="mb-10 grid grid-cols-[minmax(0,1fr)_auto] items-center gap-4">
          <Link to="/careers" className="min-w-0 text-sm text-ink-muted underline-offset-4 hover:text-navy hover:underline">← {copy[lang].back}</Link>
          <LanguageSwitch lang={lang} onChange={setLang} />
        </div>
        <PrivacyNotice lang={lang} notice={noticeInForce(lang)} />
      </div>
    </div>
  );
}
