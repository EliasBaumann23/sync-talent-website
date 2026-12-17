import { createFileRoute } from '@tanstack/react-router';
import { AdminRecruiter } from '@/components/careers/recruiter/AdminRecruiter';
import { ApplicationsDashboard } from '@/components/careers/recruiter/ApplicationsDashboard';
import { pageHead } from '@/lib/seo';

export const Route = createFileRoute('/_authenticated/admin/applications/')({
  head: () => {
    const h = pageHead({ path: '/admin/applications', title: 'Applications | Sync Talent', description: 'Private recruitment workspace.' });
    return { ...h, meta: [...h.meta, { name: 'robots', content: 'noindex,nofollow' }] };
  },
  component: Page,
});

function Page() {
  return <AdminRecruiter><ApplicationsDashboard /></AdminRecruiter>;
}
