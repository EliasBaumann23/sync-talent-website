// Development-only preview of the recruiter workspace with FICTIONAL data. Loaded only by the dev server.
// It has its own in-memory data and its own query cache, so nothing here can mix with the real portal.
import { useMemo, useRef, useState } from 'react';
import { QueryClient, QueryClientProvider } from '@tanstack/react-query';
import { ApplicationDetailView } from './ApplicationDetail';
import { ApplicationsDashboard } from './ApplicationsDashboard';
import { RecruiterProvider, type RecruiterContextValue } from './context';
import { FIXTURE_ADMIN, FIXTURE_EDITOR, fixtureApi } from './fixtures';

export default function RecruiterDevPreview() {
  const [role, setRole] = useState('admin');
  const [dataset, setDataset] = useState('sample');
  const [conflict, setConflict] = useState(false);
  const [open, setOpen] = useState<string | null>(null);
  const conflictRef = useRef(false);
  conflictRef.current = conflict;
  const client = useMemo(() => new QueryClient({ defaultOptions: { queries: { retry: false } } }), [role, dataset]);
  const value = useMemo<RecruiterContextValue>(() => ({
    api: fixtureApi({ role, empty: dataset === 'empty', conflictNext: () => { const now = conflictRef.current; if (now) setConflict(false); return now; } }),
    role, userId: role === 'admin' ? FIXTURE_ADMIN : FIXTURE_EDITOR,
    LinkTo: ({ id, children, ...rest }) => <button type="button" {...rest} onClick={() => { setOpen(id ?? null); window.scrollTo(0, 0); }}>{children}</button>,
  }), [role, dataset]);
  const select = (label: string, options: string[], current: string, onChange: (v: string) => void) => (
    <label className="flex items-center gap-2 text-xs">{label}
      <select aria-label={label} value={current} onChange={(e) => { onChange(e.target.value); setOpen(null); }} className="rounded-sm border border-border bg-background px-2 py-1">{options.map((o) => <option key={o}>{o}</option>)}</select>
    </label>
  );
  return (
    <div className="min-h-screen bg-background">
      <div className="border-b border-border bg-muted" data-testid="recruiter-preview-bar">
        <div className="container-x flex flex-wrap items-center gap-x-6 gap-y-2 py-3">
          <strong className="text-xs">Development preview · FICTIONAL candidates · no database, nothing is stored</strong>
          {select('Role', ['admin', 'editor'], role, setRole)}
          {select('Data', ['sample', 'empty'], dataset, setDataset)}
          <label className="flex items-center gap-2 text-xs"><input type="checkbox" checked={conflict} onChange={(e) => setConflict(e.target.checked)} />Simulate a colleague's change before my next status change</label>
        </div>
      </div>
      <div className="container-x py-8">
        <p className="eyebrow">Job Management Portal</p>
        <div className="mt-8">
          {/* The key remounts the screens with the new data source and an empty cache whenever the role or data set changes. */}
          <QueryClientProvider key={`${role}-${dataset}`} client={client}>
            <RecruiterProvider value={value}>{open ? <ApplicationDetailView key={open} id={open} /> : <ApplicationsDashboard />}</RecruiterProvider>
          </QueryClientProvider>
        </div>
      </div>
    </div>
  );
}
