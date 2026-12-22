// Admin only: whether every erasure has its record in the backup store. An erasure made during a backup outage is
// not complete until that record exists; these notes keep it visible until then.
import { useQuery } from '@tanstack/react-query';
import { formatDateTime } from '@/lib/careers/recruiter';
import { erasureRecordState } from '@/lib/careers/recruiter-data';
import { APPS_KEY, useRecruiter } from './context';

const useErasureRecords = (enabled: boolean) => {
  const { api } = useRecruiter();
  return useQuery({ queryKey: [APPS_KEY, 'erasure-records'], queryFn: () => api.erasureRecords(), enabled, refetchInterval: (q) => (q.state.data && (q.state.data.pending.length > 0 || q.state.data.store === 'unavailable') ? 60_000 : false) });
};
const note = 'mt-5 border-l-2 pl-4 text-sm';

/** On the Applications page: shown only while something is outstanding. */
export function PendingErasuresBanner() {
  const { role, LinkTo } = useRecruiter();
  const query = useErasureRecords(role === 'admin');
  if (role !== 'admin' || !query.data || query.data.pending.length === 0) return null;
  const { store, pending } = query.data, apps = pending.filter((p) => p.application_id);
  return (
    <div role="alert" className={`${note} border-destructive`} data-testid="erasures-pending">
      <p className="font-medium">{store === 'available' ? `${pending.length} erasure ${pending.length === 1 ? 'record is' : 'records are'} not yet in the backup store. The ${pending.length === 1 ? 'erasure is' : 'erasures are'} not complete.` : `The backup store does not answer. ${pending.length} erasure ${pending.length === 1 ? 'record' : 'records'} since the last completed backup could not be confirmed.`}</p>
      <p className="mt-1 text-muted-foreground">The system writes the missing records by itself as soon as the store answers. Keep every message "Careers: erasure without backup record" in the team mailbox until this note disappears.</p>
      {apps.length > 0 && <ul className="mt-2 space-y-1">{apps.slice(0, 10).map((p) => <li key={p.application_id}><LinkTo id={p.application_id ?? ''} className="underline underline-offset-4">Erased application</LinkTo> <span className="text-muted-foreground">· {formatDateTime(p.erased_at)}</span></li>)}</ul>}
    </div>
  );
}

/** On an erased application. */
export function ErasureRecordNote({ applicationId }: { applicationId: string }) {
  const { role } = useRecruiter();
  const query = useErasureRecords(role === 'admin');
  if (role !== 'admin') return null;
  if (query.error) return <p role="alert" className={`${note} border-destructive`} data-testid="erasure-record">Whether the backup store holds the record of this erasure could not be checked. Until it is confirmed, do not treat the erasure as complete.</p>;
  if (!query.data) return null;
  const state = erasureRecordState(query.data, applicationId);
  if (state === 'stored') return <p role="note" className={`${note} border-accent`} data-testid="erasure-record">The record of this erasure is stored in the backup store.</p>;
  return (
    <p role="alert" className={`${note} border-destructive`} data-testid="erasure-record">
      {state === 'pending' ? 'This erasure is not complete: its record is not yet in the backup store.' : 'This erasure is not confirmed as complete: the backup store does not answer, so its record could not be checked.'}
      {' '}The system writes the record by itself as soon as the store answers. Keep the message "Careers: erasure without backup record" in the team mailbox until then.
    </p>
  );
}
