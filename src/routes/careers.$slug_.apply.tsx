import { createFileRoute, ClientOnly } from '@tanstack/react-router';
import { useSuspenseQuery } from '@tanstack/react-query';
import { Suspense, useState } from 'react';
import { publicJobsQuery } from '@/lib/careers/data';
import { safeHttps } from '@/lib/careers/model';
import { browserLanguages, initialLanguage, type Lang } from '@/lib/careers/application';
import { SiteLayout } from '@/components/site/SiteLayout';
import { Loading, PublicFeedBoundary } from '@/components/careers/Common';
import { ApplicationUnavailable, ApplyShell } from '@/components/careers/apply/ApplyShell';
import { pageHead } from '@/lib/seo';

export const Route = createFileRoute('/careers/$slug_/apply')({
  head: ({ params }) => {
    const h = pageHead({ path: `/careers/${params.slug}/apply`, title: 'Apply for This Position | Sync Talent', description: 'Application page for a career opportunity with Sync Talent.' });
    return { ...h, meta: [...h.meta, { name: 'robots', content: 'noindex,nofollow' }] };
  },
  component: Page,
});

function Page() {
  return (
    <SiteLayout>
      <ClientOnly fallback={<Loading />}>
        <PublicFeedBoundary>
          <Suspense fallback={<Loading />}>
            <Apply />
          </Suspense>
        </PublicFeedBoundary>
      </ClientOnly>
    </SiteLayout>
  );
}

// Native applications are not operational: this page never renders the application form and never collects data.
// It reads only the public vacancy projection, the same source as the vacancy page.
function Apply() {
  const { slug } = Route.useParams();
  const { data } = useSuspenseQuery(publicJobsQuery(slug));
  const job = data[0];
  const open = job && (!job.expires_at || new Date(job.expires_at).getTime() > Date.now());
  const [lang, setLang] = useState<Lang>(() => initialLanguage(job ? [job.title, job.summary, job.about_opportunity] : [], browserLanguages()));
  if (!job || !open) {
    return (
      <ApplyShell lang={lang} onLangChange={setLang}>
        <ApplicationUnavailable lang={lang} kind="closed" />
      </ApplyShell>
    );
  }
  const external = job.application_method !== 'native' && safeHttps(job.application_url);
  return (
    <ApplyShell lang={lang} onLangChange={setLang} vacancy={job}>
      {external ? <ApplicationUnavailable lang={lang} kind="external" vacancy={job} externalUrl={job.application_url ?? undefined} /> : <ApplicationUnavailable lang={lang} kind="disabled" vacancy={job} />}
    </ApplyShell>
  );
}
