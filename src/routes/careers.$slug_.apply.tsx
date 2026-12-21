import { createFileRoute, ClientOnly } from '@tanstack/react-router';
import { keepPreviousData, useQuery, useSuspenseQuery } from '@tanstack/react-query';
import { Suspense, useMemo, useRef, useState } from 'react';
import { publicJobsQuery } from '@/lib/careers/data';
import { safeHttps } from '@/lib/careers/model';
import { browserLanguages, initialLanguage, type Lang } from '@/lib/careers/application';
import { SiteLayout } from '@/components/site/SiteLayout';
import { Loading, PublicFeedBoundary } from '@/components/careers/Common';
import { ApplicationForm } from '@/components/careers/apply/ApplicationForm';
import { ApplicationUnavailable, ApplyShell } from '@/components/careers/apply/ApplyShell';
import { createSubmitter, fetchApplyContext, type ApplyContext } from '@/lib/careers/apply-client';
import { copy } from '@/lib/careers/application-copy';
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

// The form is shown only when the application service itself says that this vacancy accepts applications now: native
// applications switched on, the vacancy active, a Privacy Notice in force that this site publishes, and the security
// verification configured. In every other case, and whenever the service cannot be reached, the page states that
// applications are not available and collects nothing. No address parameter or browser setting can change that.
function Apply() {
  const { slug } = Route.useParams();
  const { data } = useSuspenseQuery(publicJobsQuery(slug));
  const job = data[0];
  const open = !!job && (!job.expires_at || new Date(job.expires_at).getTime() > Date.now());
  const [lang, setLang] = useState<Lang>(() => initialLanguage(job ? [job.title, job.summary, job.about_opportunity] : [], browserLanguages()));
  const [done, setDone] = useState(false);
  const external = !!job && job.application_method !== 'native' && safeHttps(job.application_url);
  const context = useQuery({ queryKey: ['careers-apply-context', slug, lang], queryFn: () => fetchApplyContext(slug, lang), enabled: open && !external && !done, placeholderData: keepPreviousData, staleTime: 60_000, retry: false, refetchOnWindowFocus: false });
  const latest = useRef<ApplyContext | undefined>(undefined);
  latest.current = context.isPlaceholderData ? undefined : context.data;
  const submit = useMemo(() => createSubmitter(() => latest.current), []);
  if (!job || !open) {
    return (
      <ApplyShell lang={lang} onLangChange={setLang}>
        <ApplicationUnavailable lang={lang} kind="closed" />
      </ApplyShell>
    );
  }
  if (external) {
    return (
      <ApplyShell lang={lang} onLangChange={setLang} vacancy={job}>
        <ApplicationUnavailable lang={lang} kind="external" vacancy={job} externalUrl={job.application_url ?? undefined} />
      </ApplyShell>
    );
  }
  const ctx = context.data;
  return (
    <ApplyShell lang={lang} onLangChange={setLang} vacancy={job} confirmed={done}>
      {!ctx ? <p role="status" className="py-10 text-ink-muted">{copy[lang].checking}</p>
        : ctx.accepting ? <ApplicationForm slug={slug} lang={lang} submit={submit} onDone={() => setDone(true)} privacyNoticeVersion={ctx.notice.version} verificationSiteKey={ctx.siteKey}
            notice={{ version: ctx.notice.version, effectiveDate: ctx.notice.effectiveDate }} onNoticeChanged={() => void context.refetch()} />
        : <ApplicationUnavailable lang={lang} kind={ctx.reason} vacancy={ctx.reason === 'closed' ? undefined : job} />}
    </ApplyShell>
  );
}
