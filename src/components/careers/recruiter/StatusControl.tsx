import { useState } from 'react';
import { useMutation, useQueryClient } from '@tanstack/react-query';
import { Button } from '@/components/ui/button';
import { Dialog, DialogContent, DialogDescription, DialogHeader, DialogTitle } from '@/components/ui/dialog';
import { DropdownMenu, DropdownMenuContent, DropdownMenuItem, DropdownMenuLabel, DropdownMenuTrigger } from '@/components/ui/dropdown-menu';
import { cvLabels, statusLabel, statusLabels, statusTransitions, type AppStatus, type CvState, type Transition } from '@/lib/careers/recruiter';
import { APPS_KEY, useRecruiter } from './context';

const tone: Record<string, string> = {
  new: 'border-accent text-foreground', in_review: 'border-border text-foreground', shortlisted: 'border-border text-foreground', interview: 'border-border text-foreground',
  hired: 'border-foreground bg-foreground text-background', rejected: 'border-border text-muted-foreground', withdrawn: 'border-border text-muted-foreground',
};
export function StatusBadge({ status }: { status: string }) {
  return <span className={`inline-flex whitespace-nowrap rounded-sm border px-2 py-0.5 text-xs font-medium ${tone[status] ?? 'border-border text-muted-foreground'}`}>{statusLabel(status)}</span>;
}
export function CvBadge({ state }: { state: CvState }) {
  const mark = state === 'available' ? 'bg-accent' : state === 'quarantined' || state === 'rejected' ? 'bg-destructive' : 'bg-muted-foreground/50';
  return (
    <span className="inline-flex items-center gap-1.5 whitespace-nowrap text-xs text-muted-foreground">
      <span aria-hidden className={`h-2 w-2 shrink-0 rounded-full ${mark}`} />
      <span><span className="sr-only">CV: </span>{cvLabels[state]}</span>
    </span>
  );
}

// One status control for the Kanban cards and the detail page. The new status is shown only after the database confirmed it:
// on success, failure or conflict every workspace query is refreshed from the server.
// `onProblem` lets a list show the message in a fixed place, because a refreshed card may move to another column.
export function StatusControl({ id, status, anonymized, name, compact = false, onProblem }: { id: string; status: string; anonymized: boolean; name: string; compact?: boolean; onProblem?: (message: string) => void }) {
  const { api, role } = useRecruiter();
  const qc = useQueryClient();
  const [pending, setPending] = useState<Transition | null>(null);
  const options = statusTransitions(role, status, anonymized);
  const change = useMutation({
    mutationFn: async (to: AppStatus) => {
      const result = await api.changeStatus(id, status, to);
      if (result === 'conflict') throw new Error('This application was changed by someone else in the meantime. The latest information is now shown; nothing was overwritten.');
    },
    onError: (error) => onProblem?.(`${name}: ${error.message}`),
    onSettled: async () => {
      setPending(null);
      await qc.invalidateQueries({ queryKey: [APPS_KEY] });
    },
  });
  if (options.length === 0) {
    return compact ? null : <p className="text-sm text-muted-foreground">{anonymized ? 'This application has been anonymized and can no longer be changed.' : 'No status changes are available for your role.'}</p>;
  }
  return (
    <div className="min-w-0">
      <DropdownMenu>
        <DropdownMenuTrigger asChild>
          <Button variant="outline" size="sm" disabled={change.isPending} aria-label={`Change status of ${name}, currently ${statusLabel(status)}`}>
            {change.isPending ? 'Saving…' : compact ? 'Move' : 'Change status'}
          </Button>
        </DropdownMenuTrigger>
        <DropdownMenuContent align="start">
          <DropdownMenuLabel>Move to</DropdownMenuLabel>
          {options.map((option) => (
            <DropdownMenuItem key={option.to} onSelect={() => { change.reset(); if (option.confirm) setPending(option); else change.mutate(option.to); }}>
              {statusLabels[option.to]}{option.confirm ? ' …' : ''}
            </DropdownMenuItem>
          ))}
        </DropdownMenuContent>
      </DropdownMenu>
      {change.error && !onProblem && <p role="alert" className="mt-2 text-xs text-destructive">{change.error.message}</p>}
      <Dialog open={!!pending} onOpenChange={(open) => { if (!open && !change.isPending) setPending(null); }}>
        <DialogContent>
          <DialogHeader>
            <DialogTitle>Confirm status change</DialogTitle>
            <DialogDescription>
              {name}: {statusLabel(status)} → {pending ? statusLabels[pending.to] : ''}. This change is recorded in the activity history and requires Admin authorization.
            </DialogDescription>
          </DialogHeader>
          <div className="flex flex-wrap gap-3">
            <Button disabled={change.isPending} onClick={() => { if (pending) change.mutate(pending.to); }}>{change.isPending ? 'Saving…' : `Confirm ${pending ? statusLabels[pending.to] : ''}`}</Button>
            <Button variant="outline" disabled={change.isPending} onClick={() => setPending(null)}>Cancel</Button>
          </div>
        </DialogContent>
      </Dialog>
    </div>
  );
}
