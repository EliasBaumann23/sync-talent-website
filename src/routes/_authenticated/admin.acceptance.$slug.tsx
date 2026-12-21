import { createFileRoute, Link } from '@tanstack/react-router';
import { keepPreviousData, useQuery } from '@tanstack/react-query';
import { useMemo, useRef, useState } from 'react';
import { ApplicationForm } from '@/components/careers/apply/ApplicationForm';
import { ApplicationUnavailable, ApplyShell } from '@/components/careers/apply/ApplyShell';
import { supabase } from '@/integrations/supabase/client';
import { createSubmitter, fetchApplyContext, type AcceptanceOptions, type ApplyContext } from '@/lib/careers/apply-client';
import { type Lang } from '@/lib/careers/application';
import { acceptanceNotices } from '@/lib/careers/privacy-notices';
import { TEST_SLUG_PREFIX } from '@/lib/careers/recruiter-data';
import { pageHead } from '@/lib/seo';

// Technical acceptance page: the real application form, for a fictional acceptance-test vacancy only, for a signed-in
// Admin only. Such vacancies are never public; the application service verifies the Admin's session on every step and
// treats the vacancy as closed for everybody else. FICTIONAL data only: nothing entered here may describe a real person.
export const Route = createFileRoute('/_authenticated/admin/acceptance/$slug')({
  head: () => {
    const h = pageHead({ path: '/admin/acceptance', title: 'Acceptance test | Sync Talent', description: 'Private technical acceptance page.' });
    return { ...h, meta: [...h.meta, { name: 'robots', content: 'noindex,nofollow' }] };
  },
  component: Page,
});

const acceptance: AcceptanceOptions = { notices: acceptanceNotices, session: async () => (await supabase.auth.getSession()).data.session?.access_token ?? null };

function Page() {
  const { slug } = Route.useParams();
  const { staff } = Route.useRouteContext();
  const allowed = staff.role === 'admin' && slug.startsWith(TEST_SLUG_PREFIX);
  const [lang, setLang] = useState<Lang>('en');
  const [done, setDone] = useState(false);
  const job = useQuery({ queryKey: ['careers-acceptance-job', slug], enabled: allowed, retry: false, queryFn: async () => {
    const { data, error } = await supabase.from('careers_jobs').select('slug,title,location_display,work_model,employment_type,status').eq('slug', slug).maybeSingle();
    if (error) throw new Error('unavailable');
    return data;
  } });
  const context = useQuery({ queryKey: ['careers-acceptance-context', slug, lang], queryFn: () => fetchApplyContext(slug, lang, acceptance), enabled: allowed && !!job.data && !done, placeholderData: keepPreviousData, staleTime: 60_000, retry: false, refetchOnWindowFocus: false });
  const latest = useRef<ApplyContext | undefined>(undefined);
  latest.current = context.isPlaceholderData ? undefined : context.data;
  const submit = useMemo(() => createSubmitter(() => latest.current, acceptance), []);
  const ctx = context.data;
  return (
    <div data-testid="acceptance-page">
      <p role="note" className="border-l-2 border-accent pl-4 text-sm">
        <strong>Acceptance test.</strong> Fictional data only. This vacancy is not public and does not count in the application counters. <Link to="/admin/applications" className="underline underline-offset-4">Back to Applications</Link>
      </p>
      {!allowed ? <p role="alert" className="py-10" data-testid="acceptance-denied">This page is available to an Admin for acceptance-test vacancies only.</p>
        : job.isPending ? <p role="status" className="py-10 text-muted-foreground">Loading…</p>
        : !job.data ? <p role="alert" className="py-10" data-testid="acceptance-missing">This acceptance-test vacancy does not exist.</p>
        : (
          <ApplyShell lang={lang} onLangChange={setLang} vacancy={job.data} confirmed={done}>
            {!ctx ? <p role="status" className="py-10 text-muted-foreground">Checking whether applications are open…</p>
              : ctx.accepting ? <ApplicationForm slug={slug} lang={lang} submit={submit} onDone={() => setDone(true)} privacyNoticeVersion={ctx.notice.version} verificationSiteKey={ctx.siteKey}
                  notice={{ version: ctx.notice.version, effectiveDate: ctx.notice.effectiveDate }} onNoticeChanged={() => void context.refetch()} />
              : <ApplicationUnavailable lang={lang} kind={ctx.reason} />}
          </ApplyShell>
        )}
    </div>
  );
}
