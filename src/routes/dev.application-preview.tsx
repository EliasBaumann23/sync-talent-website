import { createFileRoute, ClientOnly, notFound } from '@tanstack/react-router';
import { lazy, Suspense } from 'react';
import { SiteLayout } from '@/components/site/SiteLayout';
import { Loading } from '@/components/careers/Common';

// Exists only on the development server. In any published build the address returns "not found"
// and the preview code, the form included, is left out of the bundle.
const Preview = import.meta.env.DEV ? lazy(() => import('@/components/careers/apply/DevPreview')) : null;

export const Route = createFileRoute('/dev/application-preview')({
  beforeLoad: () => {
    if (!import.meta.env.DEV) throw notFound();
  },
  head: () => ({ meta: [{ title: 'Application preview (development only)' }, { name: 'robots', content: 'noindex,nofollow' }] }),
  component: Page,
});

function Page() {
  if (!Preview) return null;
  return (
    <SiteLayout>
      <ClientOnly fallback={<Loading />}>
        <Suspense fallback={<Loading />}>
          <Preview />
        </Suspense>
      </ClientOnly>
    </SiteLayout>
  );
}
