import { createFileRoute, ClientOnly, notFound } from '@tanstack/react-router';
import { lazy, Suspense, type ReactNode } from 'react';
import { isPreviewHost } from '@/lib/dev-preview';
import { SiteLayout } from '@/components/site/SiteLayout';
import { Loading } from '@/components/careers/Common';

// Fictional-data preview. Available on the development server and in Lovable preview builds, on preview addresses only;
// a production build answers "not found" and leaves the preview code out of the bundle (see src/lib/dev-preview.ts).
// The build condition is written out in each place on purpose: the bundler removes the preview code only when it sees it there.
const Preview = (import.meta.env.DEV || import.meta.env.MODE === 'development') ? lazy(() => import('@/components/careers/apply/DevPreview')) : null;

export const Route = createFileRoute('/dev/application-preview')({
  beforeLoad: () => {
    if (!(import.meta.env.DEV || import.meta.env.MODE === 'development') || (typeof window !== 'undefined' && !isPreviewHost(window.location.hostname))) throw notFound();
  },
  head: () => ({ meta: [{ title: 'Application preview (development only)' }, { name: 'robots', content: 'noindex,nofollow' }] }),
  component: Page,
});

// Runs in the browser only (inside ClientOnly): the address check also holds when the page was rendered by the server first.
function HostGate({ children }: { children: ReactNode }) {
  return isPreviewHost(window.location.hostname) ? <>{children}</> : <p className="container-x py-16">Page not found.</p>;
}

function Page() {
  if (!Preview) return null;
  return (
    <SiteLayout>
      <ClientOnly fallback={<Loading />}>
        <Suspense fallback={<Loading />}>
          <HostGate><Preview /></HostGate>
        </Suspense>
      </ClientOnly>
    </SiteLayout>
  );
}
