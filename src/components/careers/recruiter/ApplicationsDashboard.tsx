import { useEffect, useState, type ReactNode } from 'react';
import { keepPreviousData, useQuery, useQueryClient } from '@tanstack/react-query';
import { Button } from '@/components/ui/button';
import { Skeleton } from '@/components/ui/skeleton';
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from '@/components/ui/table';
import { control } from '@/components/careers/Common';
import {
  APPLICATION_STATUSES, COUNTER_STATUSES, CV_STATES, SOURCES, candidateName, cvLabels, emptyFilters, formatDate, hasFilters, sourceLabel, sourceLabels, statusLabels,
  type AppStatus, type CvState, type Filters,
} from '@/lib/careers/recruiter';
import type { ApplicationRow } from '@/lib/careers/recruiter-data';
import { APPS_KEY, UI_KEY, useRecruiter } from './context';
import { PendingErasuresBanner } from './ErasureRecords';
import { CvBadge, StatusBadge, StatusControl } from './StatusControl';

type View = 'table' | 'kanban';
interface UiState { filters: Filters; view: View }
const PAGE_SIZES = [25, 50, 100];
const KANBAN_STEP = 10;

function Problem({ children, retry }: { children: ReactNode; retry: () => void }) {
  return (
    <div role="alert" className="py-8 text-sm">
      <p>{children}</p>
      <Button className="mt-4" variant="outline" size="sm" onClick={retry}>Try again</Button>
    </div>
  );
}
const Rows = ({ n }: { n: number }) => <div role="status" aria-label="Loading applications" className="space-y-3 py-4">{Array.from({ length: n }, (_, i) => <Skeleton key={i} className="h-10 w-full" />)}</div>;

import { isTestPosition } from '@/lib/careers/recruiter-data';
export function ApplicationsDashboard() {
  const { api } = useRecruiter();
  const qc = useQueryClient();
  // Filters and the chosen view are kept in memory only (never in the address, storage or cookies) and are dropped on sign-out.
  const [saved] = useState(() => qc.getQueryData<UiState>(UI_KEY));
  const [filters, setFilters] = useState<Filters>(saved?.filters ?? emptyFilters);
  const [searchText, setSearchText] = useState(filters.search);
  const [view, setView] = useState<View>(saved?.view ?? 'table');
  useEffect(() => {
    const timer = setTimeout(() => setFilters((f) => (f.search === searchText.trim() ? f : { ...f, search: searchText.trim() })), 350);
    return () => clearTimeout(timer);
  }, [searchText]);
  useEffect(() => { qc.setQueryData<UiState>(UI_KEY, { filters, view }); }, [qc, filters, view]);
  const counts = useQuery({ queryKey: [APPS_KEY, 'counts'], queryFn: () => api.counts() });
  const positions = useQuery({ queryKey: [APPS_KEY, 'positions'], queryFn: () => api.positions() });
  const set = <K extends keyof Filters>(key: K, value: Filters[K]) => setFilters((f) => ({ ...f, [key]: value }));
  const total = counts.data ? APPLICATION_STATUSES.reduce((sum, s) => sum + counts.data[s], 0) : null;
  const active = hasFilters(filters) || searchText !== '';

  return (
    <>
      <h1 className="text-3xl">Applications</h1>
      <p className="mt-3 text-muted-foreground">Manage candidates across your recruitment mandates.</p>
      <PendingErasuresBanner />

      <section aria-label="All applications" className="mt-8">
        <p className="text-xs font-semibold uppercase tracking-[0.16em] text-muted-foreground">All applications</p>
        {counts.error ? <Problem retry={() => void counts.refetch()}>Application counters could not be loaded.</Problem> : (
          <dl className="mt-3 grid grid-cols-2 gap-x-5 sm:grid-cols-3 lg:grid-cols-6" data-testid="app-counters">
            {[['Total applications', total] as const, ...COUNTER_STATUSES.map((s) => [statusLabels[s], counts.data ? counts.data[s] : null] as const)].map(([label, value]) => (
              <div key={label} className="border-b-2 border-accent py-4">
                <dt className="text-sm text-muted-foreground">{label}</dt>
                <dd className="mt-1 text-3xl">{value === null ? <Skeleton className="h-9 w-10" /> : value}</dd>
              </div>
            ))}
          </dl>
        )}
      </section>

      {total === 0 ? (
        <div className="mt-12 border-t border-border py-16 text-center" data-testid="apps-empty">
          <h2 className="text-xl">No applications yet.</h2>
          <p className="mt-3 text-muted-foreground">Applications will appear here once native candidate submissions are operational.</p>
        </div>
      ) : (
        <>
          <section aria-label="Search and filters" className="mt-10 grid gap-4 sm:grid-cols-2 lg:grid-cols-4">
            <label className="flex min-w-0 flex-col gap-2 text-sm font-medium sm:col-span-2">Search
              <input type="search" autoComplete="off" className={control} placeholder="Name, email, reference, position or location" value={searchText} maxLength={200} onChange={(e) => setSearchText(e.target.value)} />
            </label>
            <label className="flex min-w-0 flex-col gap-2 text-sm font-medium">Position
              <select className={control} value={filters.jobId} onChange={(e) => set('jobId', e.target.value)}>
                <option value="">All positions</option>
                {(positions.data ?? []).map((p) => <option key={p.id} value={p.id}>{p.title} ({p.reference}){isTestPosition(p) ? ' · Acceptance test' : ''}</option>)}
              </select>
            </label>
            <label className="flex min-w-0 flex-col gap-2 text-sm font-medium">Status
              <select className={control} value={filters.status} onChange={(e) => set('status', e.target.value as AppStatus | '')}>
                <option value="">All statuses</option>
                {APPLICATION_STATUSES.map((s) => <option key={s} value={s}>{statusLabels[s]}</option>)}
              </select>
            </label>
            <label className="flex min-w-0 flex-col gap-2 text-sm font-medium">Source
              <select className={control} value={filters.source} onChange={(e) => set('source', e.target.value)}>
                <option value="">All sources</option>
                {SOURCES.map((s) => <option key={s} value={s}>{sourceLabels[s]}</option>)}
              </select>
            </label>
            <label className="flex min-w-0 flex-col gap-2 text-sm font-medium">CV security status
              <select className={control} value={filters.cv} onChange={(e) => set('cv', e.target.value as CvState | '')}>
                <option value="">Any</option>
                {CV_STATES.map((s) => <option key={s} value={s}>{cvLabels[s]}</option>)}
                <option value="none">{cvLabels.none}</option>
              </select>
            </label>
            <label className="flex min-w-0 flex-col gap-2 text-sm font-medium">Received from
              <input type="date" className={control} value={filters.from} max={filters.to || undefined} onChange={(e) => set('from', e.target.value)} />
            </label>
            <label className="flex min-w-0 flex-col gap-2 text-sm font-medium">Received to
              <input type="date" className={control} value={filters.to} min={filters.from || undefined} onChange={(e) => set('to', e.target.value)} />
            </label>
          </section>
          <div className="mt-5 flex flex-wrap items-center justify-between gap-3">
            <Button variant="ghost" size="sm" disabled={!active} onClick={() => { setSearchText(''); setFilters(emptyFilters); }}>Clear filters</Button>
            <div role="group" aria-label="View" className="inline-flex rounded-md border border-border">
              {(['table', 'kanban'] as const).map((v) => (
                <button key={v} type="button" aria-pressed={view === v} onClick={() => setView(v)} className={`min-h-9 px-4 text-sm capitalize focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-ring ${view === v ? 'bg-foreground text-background' : 'text-muted-foreground hover:text-foreground'}`}>{v}</button>
              ))}
            </div>
          </div>
          {view === 'table' ? <TableView key={JSON.stringify(filters)} filters={filters} /> : <KanbanView filters={filters} />}
        </>
      )}
    </>
  );
}

const NoResults = () => <p className="py-12 text-muted-foreground" data-testid="apps-no-results">No applications match your search and filters.</p>;

function TableView({ filters }: { filters: Filters }) {
  const { api, LinkTo } = useRecruiter();
  const [page, setPage] = useState(0);
  const [size, setSize] = useState(25);
  const query = useQuery({ queryKey: [APPS_KEY, 'list', filters, 'table', page, size], queryFn: () => api.list(filters, { offset: page * size, limit: size }), placeholderData: keepPreviousData });
  if (query.error) return <Problem retry={() => void query.refetch()}>Applications could not be loaded.</Problem>;
  if (!query.data) return <Rows n={6} />;
  const { rows, total } = query.data;
  const pages = Math.max(1, Math.ceil(total / size));
  const name = (row: ApplicationRow) => candidateName(row.first_name, row.last_name, row.anonymized);
  return (
    <section aria-label="Application results" className="mt-6" data-testid="apps-table">
      <p className="text-sm text-muted-foreground" role="status" data-testid="apps-result-count">
        {total === 0 ? 'No matching applications' : `Showing ${page * size + 1}–${Math.min(total, page * size + rows.length)} of ${total} ${hasFilters(filters) ? 'matching ' : ''}application${total === 1 ? '' : 's'}`}
      </p>
      {total === 0 ? <NoResults /> : (
        <>
          <div className="mt-4 hidden md:block">
            <Table>
              <TableHeader>
                <TableRow>{['Candidate', 'Position', 'Location', 'Status', 'CV', 'Source', 'Received', ''].map((h, i) => <TableHead key={i}>{h || <span className="sr-only">Open</span>}</TableHead>)}</TableRow>
              </TableHeader>
              <TableBody>
                {rows.map((row) => (
                  <TableRow key={row.id}>
                    <TableCell className="max-w-56 font-medium"><LinkTo id={row.id} className="break-words underline-offset-4 hover:underline">{name(row)}</LinkTo><span className="block text-xs font-normal text-muted-foreground">{row.reference}</span></TableCell>
                    <TableCell className="max-w-56 break-words">{row.position?.title ?? '—'}{isTestPosition(row.position) ? ' · Acceptance test' : ''}</TableCell>
                    <TableCell className="max-w-40 break-words">{row.location || '—'}</TableCell>
                    <TableCell><StatusBadge status={row.status} /></TableCell>
                    <TableCell><CvBadge state={row.cv} /></TableCell>
                    <TableCell className="whitespace-nowrap">{sourceLabel(row.source)}</TableCell>
                    <TableCell className="whitespace-nowrap"><time dateTime={row.submitted_at}>{formatDate(row.submitted_at)}</time></TableCell>
                    <TableCell><LinkTo id={row.id} aria-label={`Open application of ${name(row)}`} className="text-sm underline underline-offset-4">Open</LinkTo></TableCell>
                  </TableRow>
                ))}
              </TableBody>
            </Table>
          </div>
          <ul className="mt-4 divide-y divide-border border-t border-border md:hidden">
            {rows.map((row) => (
              <li key={row.id} className="py-4">
                <div className="grid grid-cols-[minmax(0,1fr)_auto] items-start gap-3">
                  <div className="min-w-0">
                    <LinkTo id={row.id} className="break-words font-medium underline-offset-4 hover:underline">{name(row)}</LinkTo>
                    <p className="mt-1 break-words text-sm text-muted-foreground">{row.position?.title ?? '—'}{isTestPosition(row.position) ? ' · Acceptance test' : ''}{row.location ? ` · ${row.location}` : ''}</p>
                  </div>
                  <StatusBadge status={row.status} />
                </div>
                <div className="mt-2 flex flex-wrap items-center gap-x-4 gap-y-1 text-xs text-muted-foreground"><CvBadge state={row.cv} /><span>{sourceLabel(row.source)}</span><time dateTime={row.submitted_at}>{formatDate(row.submitted_at)}</time></div>
              </li>
            ))}
          </ul>
          <nav aria-label="Pagination" className="mt-6 flex flex-wrap items-center justify-between gap-3 text-sm">
            <label className="flex items-center gap-2">Rows per page
              <select className={`${control} w-auto`} value={size} onChange={(e) => { setSize(Number(e.target.value)); setPage(0); }}>{PAGE_SIZES.map((n) => <option key={n}>{n}</option>)}</select>
            </label>
            <div className="flex items-center gap-3">
              <Button variant="outline" size="sm" disabled={page === 0 || query.isFetching} onClick={() => setPage(page - 1)}>Previous</Button>
              <span>Page {page + 1} of {pages}</span>
              <Button variant="outline" size="sm" disabled={page + 1 >= pages || query.isFetching} onClick={() => setPage(page + 1)}>Next</Button>
            </div>
          </nav>
        </>
      )}
    </section>
  );
}

function KanbanView({ filters }: { filters: Filters }) {
  const columns = filters.status ? [filters.status] : APPLICATION_STATUSES;
  const [problem, setProblem] = useState('');
  return (
    <>
    {problem && <div role="alert" className="mt-6 flex flex-wrap items-start justify-between gap-3 border-l-2 border-destructive pl-4 text-sm" data-testid="kanban-problem"><p className="min-w-0 break-words">{problem}</p><Button variant="ghost" size="sm" onClick={() => setProblem('')}>Dismiss</Button></div>}
    <section aria-label="Recruitment pipeline" className="relative mt-6 overflow-x-auto pb-4" data-testid="apps-kanban" tabIndex={0}>
      <div className="flex min-w-max gap-4">
        {columns.map((status) => <KanbanColumn key={`${status}-${JSON.stringify(filters)}`} status={status} filters={filters} onProblem={setProblem} />)}
      </div>
    </section>
    </>
  );
}

function KanbanColumn({ status, filters, onProblem }: { status: AppStatus; filters: Filters; onProblem: (message: string) => void }) {
  const { api, LinkTo } = useRecruiter();
  const [limit, setLimit] = useState(KANBAN_STEP);
  const query = useQuery({ queryKey: [APPS_KEY, 'list', filters, status, limit], queryFn: () => api.list(filters, { status, offset: 0, limit }), placeholderData: keepPreviousData });
  const data = query.data;
  return (
    <section aria-label={`${statusLabels[status]} column`} className="flex w-64 shrink-0 flex-col rounded-md bg-muted p-3" data-testid={`kanban-${status}`}>
      <h2 className="flex items-center justify-between gap-2 text-sm font-semibold">
        {statusLabels[status]}
        <span className="rounded-sm bg-background px-2 py-0.5 text-xs font-medium" aria-label={`${data?.total ?? 0} applications`}>{data ? data.total : '…'}</span>
      </h2>
      {query.error ? <Problem retry={() => void query.refetch()}>This column could not be loaded.</Problem> : !data ? <Rows n={2} /> : (
        <>
          <ul className="mt-3 space-y-3">
            {data.rows.map((row) => {
              const name = candidateName(row.first_name, row.last_name, row.anonymized);
              return (
                <li key={row.id} className="rounded-md border border-border bg-background p-3 text-sm">
                  <p className="break-words font-medium">{name}</p>
                  <p className="mt-1 break-words text-xs text-muted-foreground">{row.position?.title ?? '—'}{isTestPosition(row.position) ? ' · Acceptance test' : ''}</p>
                  <div className="mt-2 flex flex-wrap items-center justify-between gap-2"><time className="text-xs text-muted-foreground" dateTime={row.submitted_at}>{formatDate(row.submitted_at)}</time><CvBadge state={row.cv} /></div>
                  <div className="mt-3 flex flex-wrap items-start gap-2">
                    <Button asChild variant="outline" size="sm"><LinkTo id={row.id} aria-label={`Open application of ${name}`}>Open</LinkTo></Button>
                    <StatusControl id={row.id} status={row.status} anonymized={row.anonymized} name={name} compact onProblem={onProblem} />
                  </div>
                </li>
              );
            })}
          </ul>
          {data.total === 0 && <p className="mt-3 text-xs text-muted-foreground">{hasFilters(filters) ? 'No matching applications.' : 'No applications.'}</p>}
          {data.rows.length < data.total && (
            <div className="mt-3">
              <p className="text-xs text-muted-foreground">Showing {data.rows.length} of {data.total}</p>
              <Button className="mt-2 w-full" variant="outline" size="sm" disabled={query.isFetching} onClick={() => setLimit(limit + KANBAN_STEP)}>{query.isFetching ? 'Loading…' : 'Load more'}</Button>
            </div>
          )}
        </>
      )}
    </section>
  );
}
