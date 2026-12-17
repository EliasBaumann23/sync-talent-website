import { createFileRoute } from '@tanstack/react-router';
import { AdminRecruiter } from '@/components/careers/recruiter/AdminRecruiter';
import { ApplicationDetailView } from '@/components/careers/recruiter/ApplicationDetail';
import { pageHead } from '@/lib/seo';

// The title never contains candidate information.
export const Route = createFileRoute('/_authenticated/admin/applications/$id')({
  head: () => {
    const h = pageHead({ path: '/admin/applications', title: 'Application | Sync Talent', description: 'Private recruitment workspace.' });
    return { ...h, meta: [...h.meta, { name: 'robots', content: 'noindex,nofollow' }] };
  },
  component: Page,
});

function Page() {
  const { id } = Route.useParams();
  return <AdminRecruiter><ApplicationDetailView key={id} id={id} /></AdminRecruiter>;
}
