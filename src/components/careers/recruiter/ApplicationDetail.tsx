import { useState, type FormEvent, type ReactNode } from 'react';
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import { Button } from '@/components/ui/button';
import { Dialog, DialogContent, DialogDescription, DialogHeader, DialogTitle } from '@/components/ui/dialog';
import { Skeleton } from '@/components/ui/skeleton';
import { control } from '@/components/careers/Common';
import {
  actorLabel, candidateName, consentLabels, consentSummary, currentDocument, cvState, describeEvent, formatBytes, formatDate, formatDateTime, safeProfileLink, sourceLabel,
} from '@/lib/careers/recruiter';
import { EraseError, isTestPosition, type ApplicationDetail, type DocumentMeta, type EraseReason } from '@/lib/careers/recruiter-data';
import { APPS_KEY, useRecruiter } from './context';
import { ErasureRecordNote } from './ErasureRecords';
import { CvBadge, StatusBadge, StatusControl } from './StatusControl';

const NOTE_MAX = 5000;
const provenance: Record<string, string> = { web_form: 'application form', staff_recorded: 'recorded by staff', historical_import: 'historical import' };
const retentionClass: Record<string, string> = { recruitment: 'Recruitment', talent_pool: 'Future opportunities', hired: 'Hired', legal_hold: 'Legal hold' };

function Section({ title, children }: { title: string; children: ReactNode }) {
  const id = `sec-${title.toLowerCase().replace(/[^a-z]+/g, '-')}`;
  return <section aria-labelledby={id} className="border-t border-border py-8"><h2 id={id} className="text-xl">{title}</h2><div className="mt-5">{children}</div></section>;
}
function Facts({ items }: { items: Array<[string, ReactNode]> }) {
  return <dl className="grid gap-x-8 gap-y-4 sm:grid-cols-2">{items.map(([label, value]) => <div key={label} className="min-w-0"><dt className="text-xs font-semibold uppercase tracking-[0.12em] text-muted-foreground">{label}</dt><dd className="mt-1 break-words text-sm">{value || '—'}</dd></div>)}</dl>;
}

export function ApplicationDetailView({ id }: { id: string }) {
  const { api, LinkTo } = useRecruiter();
  const query = useQuery({ queryKey: [APPS_KEY, 'detail', id], queryFn: () => api.detail(id) });
  const back = <LinkTo className="text-sm text-muted-foreground underline-offset-4 hover:text-foreground hover:underline">← Back to Applications</LinkTo>;
  if (query.error) return <>{back}<div role="alert" className="py-10"><p>This application could not be loaded.</p><Button className="mt-4" variant="outline" onClick={() => void query.refetch()}>Try again</Button></div></>;
  if (query.data === undefined) return <>{back}<div role="status" aria-label="Loading application" className="mt-8 space-y-4"><Skeleton className="h-10 w-2/3" /><Skeleton className="h-40 w-full" /></div></>;
  // The same message whether the record does not exist or may not be read.
  if (query.data === null) return <>{back}<p role="alert" className="py-10" data-testid="app-unavailable">This application is not available.</p></>;
  return <>{back}<Detail app={query.data} /></>;
}

function Detail({ app }: { app: ApplicationDetail }) {
  const { userId, LinkTo } = useRecruiter();
  const anonymized = !!app.anonymized_at;
  const name = candidateName(app.first_name, app.last_name, anonymized);
  const profile = safeProfileLink(app.linkedin_url);
  const cv = currentDocument(app.documents);
  return (
    <article data-testid="app-detail">
      <header className="mt-6 pb-8">
        <p className="text-xs text-muted-foreground">{app.reference}</p>
        <h1 className="mt-2 break-words text-3xl">{name}</h1>
        <p className="mt-2 break-words text-muted-foreground">{app.position ? `${app.position.title} (${app.position.reference})` : 'Position not available'}</p>
        {isTestPosition(app.position) && <p role="note" className="mt-5 border-l-2 border-accent pl-4 text-sm" data-testid="app-test-record">Acceptance-test record with fictional data. It is not included in the application counters.</p>}
        {anonymized && <p role="note" className="mt-5 border-l-2 border-accent pl-4 text-sm">This application was anonymized on {formatDate(app.anonymized_at ?? '')}. Personal information has been removed and the record can no longer be changed.</p>}
        {anonymized && <ErasureRecordNote applicationId={app.id} />}
        <div className="mt-6 grid gap-6 sm:grid-cols-[minmax(0,1fr)_auto] sm:items-start">
          <Facts items={[
            ['Status', <StatusBadge key="s" status={app.status} />],
            ['Source', sourceLabel(app.source)],
            ['Received', <time key="r" dateTime={app.submitted_at}>{formatDateTime(app.submitted_at)}</time>],
            ['Last updated', <time key="u" dateTime={app.updated_at}>{formatDateTime(app.updated_at)}</time>],
          ]} />
          <StatusControl id={app.id} status={app.status} anonymized={anonymized} name={name} />
        </div>
      </header>

      <Section title="Professional profile">
        <Facts items={[
          ['First name', app.first_name], ['Last name', app.last_name], ['Email', app.email], ['Telephone', app.phone],
          ['Current location', app.location], ['Current or most recent position', app.current_position],
          ['LinkedIn profile', profile ? <a href={profile} target="_blank" rel="noopener noreferrer nofollow" className="underline underline-offset-4">{profile}</a> : app.linkedin_url],
          ['Application language', app.language === 'es' ? 'Spanish' : 'English'],
        ]} />
        <h3 className="mt-6 text-xs font-semibold uppercase tracking-[0.12em] text-muted-foreground">Comments</h3>
        <p className="mt-1 whitespace-pre-wrap break-words text-sm">{app.comments || '—'}</p>
        {app.match_status === 'suggested' && <p role="note" className="mt-6 text-sm text-muted-foreground">A possible existing candidate record was identified for this application. Confirming or rejecting a match is an Admin decision and is not available in this workspace yet.</p>}
        {app.candidate?.merged && <p role="note" className="mt-6 text-sm text-muted-foreground">The candidate record linked to this application has been merged into another record.</p>}
      </Section>

      <Section title="Documents">
        {app.documents.length === 0 ? <p className="text-sm text-muted-foreground">No CV is recorded for this application.</p> : (
          <ul className="divide-y divide-border" data-testid="app-documents">
            {app.documents.map((doc) => (
              <li key={doc.id} className="grid gap-2 py-3 text-sm sm:grid-cols-[minmax(0,1fr)_auto] sm:items-center">
                <div className="min-w-0">
                  <p className="break-words font-medium">{doc.original_filename}</p>
                  <p className="mt-1 text-xs text-muted-foreground">{doc.detected_type.toUpperCase()} · {formatBytes(doc.size_bytes)} · received {formatDate(doc.created_at)}{doc === cv ? '' : ' · earlier version'}</p>
                </div>
                <div className="flex flex-wrap items-center gap-4"><CvBadge state={cvState(doc)} />{!anonymized && cvState(doc) === 'available' && <DownloadCv app={app} doc={doc} />}</div>
              </li>
            ))}
          </ul>
        )}
        <p className="mt-4 text-sm text-muted-foreground">A CV can be downloaded only after it passed both security checks. Every download is recorded in the activity history with the staff member and the time.</p>
      </Section>

      <Notes app={app} anonymized={anonymized} />

      <Section title="Activity history">
        {app.events.length === 0 ? <p className="text-sm text-muted-foreground">No activity recorded.</p> : (
          <ol className="divide-y divide-border" data-testid="app-activity">
            {app.events.map((event) => {
              const { title, note } = describeEvent(event);
              return (
                <li key={event.id} className="grid gap-1 py-3 text-sm sm:grid-cols-[minmax(0,1fr)_auto]">
                  <div className="min-w-0"><p>{title}</p>{note && <p className="mt-1 text-muted-foreground">{note}</p>}</div>
                  <p className="text-xs text-muted-foreground sm:text-right">{actorLabel(event.actor_user_id, userId)} · <time dateTime={event.created_at}>{formatDateTime(event.created_at)}</time></p>
                </li>
              );
            })}
          </ol>
        )}
      </Section>

      <Section title="Privacy and consent">
        <div className="grid gap-8 sm:grid-cols-2" data-testid="app-consent">
          {([['recruitment', 'Recruitment consent'], ['talent_pool', 'Future opportunities consent']] as const).map(([purpose, label]) => {
            const { state, latest, history } = consentSummary(app.consents, purpose);
            return (
              <div key={purpose} className="min-w-0 text-sm">
                <h3 className="text-xs font-semibold uppercase tracking-[0.12em] text-muted-foreground">{label}</h3>
                <p className="mt-1 font-medium" data-testid={`consent-${purpose}`}>{consentLabels[state]}</p>
                {latest ? (
                  <>
                    <p className="mt-1 text-muted-foreground">Recorded {formatDateTime(latest.recorded_at)} ({provenance[latest.provenance] ?? 'other source'})</p>
                    <p className="mt-1 text-muted-foreground">Privacy Notice version: {latest.notice_version ?? 'not recorded'}</p>
                    {history.length > 1 && <ul className="mt-2 text-xs text-muted-foreground">{history.map((h, i) => <li key={i}>{formatDate(h.recorded_at)}: {consentLabels[h.action as 'granted'] ?? 'Other'}</li>)}</ul>}
                  </>
                ) : <p className="mt-1 text-muted-foreground">No consent record exists for this purpose.</p>}
              </div>
            );
          })}
        </div>
        <div className="mt-8">
          <Facts items={[
            ['Recorded retention date (application)', app.retention_until ? formatDate(app.retention_until) : 'Not recorded'],
            ['Retention category (candidate)', app.candidate ? retentionClass[app.candidate.retention_class] ?? 'Other' : 'No candidate record linked'],
          ]} />
        </div>
        <p className="mt-4 text-xs text-muted-foreground">Dates shown are the ones recorded in the database. The retention date is recalculated once a day; when it is reached, the CV is deleted and the application is anonymized automatically, except for Hired and Legal hold.</p>
        <PrivacyActions app={app} anonymized={anonymized} />
      </Section>

      <Section title="Other applications by this candidate">
        {!app.candidate ? <p className="text-sm text-muted-foreground">No confirmed candidate record is linked to this application.</p> : app.related.length === 0 ? <p className="text-sm text-muted-foreground">No other applications are linked to this candidate.</p> : (
          <ul className="divide-y divide-border" data-testid="app-related">
            {app.related.map((r) => (
              <li key={r.id} className="grid grid-cols-[minmax(0,1fr)_auto] items-center gap-3 py-3 text-sm">
                <div className="min-w-0"><LinkTo id={r.id} className="break-words underline underline-offset-4">{r.position_title ?? 'Position not available'}</LinkTo><p className="mt-1 text-xs text-muted-foreground">{r.reference} · received {formatDate(r.submitted_at)}</p></div>
                <StatusBadge status={r.status} />
              </li>
            ))}
          </ul>
        )}
      </Section>
    </article>
  );
}

function DownloadCv({ app, doc }: { app: ApplicationDetail; doc: DocumentMeta }) {
  const { api } = useRecruiter();
  const qc = useQueryClient();
  const get = useMutation({
    mutationFn: () => api.downloadCv(doc.id),
    onSuccess: ({ file, filename }) => {
      // The file is handed to the browser from memory; no address of the stored document exists on this page.
      const link = document.createElement('a'), address = URL.createObjectURL(file);
      link.href = address; link.download = filename; link.rel = 'noopener';
      document.body.appendChild(link); link.click(); link.remove();
      setTimeout(() => URL.revokeObjectURL(address), 60_000);
    },
    onSettled: () => qc.invalidateQueries({ queryKey: [APPS_KEY, 'detail', app.id] }),
  });
  return (
    <span className="inline-flex flex-col items-start gap-1">
      <Button size="sm" variant="outline" disabled={get.isPending} onClick={() => get.mutate()} aria-label={`Download CV of application ${app.reference}`}>{get.isPending ? 'Preparing…' : 'Download CV'}</Button>
      {get.error && <span role="alert" className="max-w-xs text-xs text-destructive">{get.error.message}</span>}
    </span>
  );
}

const eraseReasons: Array<[EraseReason, string]> = [['data_request', 'The candidate asked for their data to be deleted'], ['consent_withdrawal', 'The candidate withdrew the recruitment consent'], ['manual', 'Other documented reason']];
function PrivacyActions({ app, anonymized }: { app: ApplicationDetail; anonymized: boolean }) {
  const { api, role } = useRecruiter();
  const qc = useQueryClient();
  const [open, setOpen] = useState<'erase' | 'withdraw' | null>(null);
  const [reason, setReason] = useState<EraseReason>('data_request');
  const [typed, setTyped] = useState('');
  const refresh = () => qc.invalidateQueries({ queryKey: [APPS_KEY] });
  const [outage, setOutage] = useState(false);
  const erase = useMutation({ mutationFn: () => api.erase(app.id, reason, outage), onSuccess: () => setOpen(null), onSettled: refresh });
  const storeDown = erase.error instanceof EraseError && erase.error.code === 'ledger_unavailable';
  const withdraw = useMutation({ mutationFn: () => api.withdrawFutureConsent(app.id), onSuccess: () => setOpen(null), onSettled: refresh });
  if (anonymized || role !== 'admin') return null;
  const future = consentSummary(app.consents, 'talent_pool').state === 'granted';
  const held = app.status === 'hired' || app.candidate?.retention_class === 'hired' || app.candidate?.retention_class === 'legal_hold';
  const busy = erase.isPending || withdraw.isPending;
  const close = () => { if (!busy) { setOpen(null); setTyped(''); setOutage(false); erase.reset(); withdraw.reset(); } };
  return (
    <div className="mt-8 border-t border-border pt-6" data-testid="app-privacy-actions">
      <h3 className="text-xs font-semibold uppercase tracking-[0.12em] text-muted-foreground">Privacy requests (Admin)</h3>
      <div className="mt-3 flex flex-wrap gap-3">
        {future && <Button size="sm" variant="outline" onClick={() => setOpen('withdraw')}>Record withdrawal of future-opportunities consent</Button>}
        <Button size="sm" variant="outline" className="border-destructive text-destructive" onClick={() => setOpen('erase')}>Erase this application</Button>
      </div>
      <Dialog open={open === 'withdraw'} onOpenChange={(o) => { if (!o) close(); }}>
        <DialogContent>
          <DialogHeader>
            <DialogTitle>Record consent withdrawal</DialogTitle>
            <DialogDescription>Records that the candidate no longer agrees to be kept for future opportunities. The record is permanent and appears in the activity history. The retention date is recalculated by the next daily run; this application itself stays in its recruitment process.</DialogDescription>
          </DialogHeader>
          {withdraw.error && <p role="alert" className="text-sm text-destructive">{withdraw.error.message}</p>}
          <div className="flex flex-wrap gap-3"><Button disabled={busy} onClick={() => withdraw.mutate()}>{withdraw.isPending ? 'Saving…' : 'Record withdrawal'}</Button><Button variant="outline" disabled={busy} onClick={close}>Cancel</Button></div>
        </DialogContent>
      </Dialog>
      <Dialog open={open === 'erase'} onOpenChange={(o) => { if (!o) close(); }}>
        <DialogContent>
          <DialogHeader>
            <DialogTitle>Erase this application</DialogTitle>
            <DialogDescription>The CV is deleted from storage and from the backup, and the application is anonymized: name, contact details, comments and notes are removed. The candidate record is anonymized too when no other application depends on it. This cannot be undone.</DialogDescription>
          </DialogHeader>
          {held && <p role="note" className="border-l-2 border-accent pl-4 text-sm">This application is marked Hired or Legal hold. Erase it only when the obligation to keep it has ended.</p>}
          <label className="flex flex-col gap-2 text-sm font-medium">Reason
            <select className={control} value={reason} onChange={(e) => setReason(e.target.value as EraseReason)}>{eraseReasons.map(([value, label]) => <option key={value} value={value}>{label}</option>)}</select>
          </label>
          <label className="flex flex-col gap-2 text-sm font-medium">Type the application reference to confirm ({app.reference})
            <input className={control} value={typed} onChange={(e) => setTyped(e.target.value)} autoComplete="off" />
          </label>
          {erase.error && <p role="alert" className="text-sm text-destructive">{erase.error.message}</p>}
          {(storeDown || outage) && (
            <label className="flex items-start gap-3 border-l-2 border-destructive pl-4 text-sm" data-testid="erase-during-outage">
              <input type="checkbox" className="mt-1" checked={outage} onChange={(e) => setOutage(e.target.checked)} />
              <span>Erase now although the backup store is unreachable. The application is erased here at once, and a notice with its identifiers is sent to the team mailbox first; without that notice nothing is erased. The erasure is not complete until the backup store holds its record, which the system writes by itself when the store answers again. Keep the notice until then. Use this only when the outage lasts and the request cannot wait.</span>
            </label>
          )}
          <div className="flex flex-wrap gap-3"><Button variant="destructive" disabled={busy || typed.trim() !== app.reference} onClick={() => erase.mutate()}>{erase.isPending ? 'Erasing…' : 'Erase permanently'}</Button><Button variant="outline" disabled={busy} onClick={close}>Cancel</Button></div>
        </DialogContent>
      </Dialog>
    </div>
  );
}

function Notes({ app, anonymized }: { app: ApplicationDetail; anonymized: boolean }) {
  const { api, userId } = useRecruiter();
  const qc = useQueryClient();
  const [body, setBody] = useState('');
  const add = useMutation({
    mutationFn: () => api.addNote(app.id, body),
    onSuccess: async () => { setBody(''); await qc.invalidateQueries({ queryKey: [APPS_KEY, 'detail', app.id] }); },
  });
  const empty = body.trim().length === 0;
  const submit = (event: FormEvent) => { event.preventDefault(); if (!empty && !add.isPending) add.mutate(); };
  return (
    <Section title="Recruiter notes">
      {app.notes.length === 0 ? <p className="text-sm text-muted-foreground">No notes yet.</p> : (
        <ol className="space-y-4" data-testid="app-notes">
          {app.notes.map((note) => (
            <li key={note.id} className="border-l-2 border-border pl-4 text-sm">
              <p className="whitespace-pre-wrap break-words">{note.body}</p>
              <p className="mt-1 text-xs text-muted-foreground">{actorLabel(note.author_user_id, userId)} · <time dateTime={note.created_at}>{formatDateTime(note.created_at)}</time></p>
            </li>
          ))}
        </ol>
      )}
      {anonymized ? <p className="mt-6 text-sm text-muted-foreground">Notes cannot be added to an anonymized application.</p> : (
        <form className="mt-6 max-w-2xl" onSubmit={submit}>
          <label className="flex flex-col gap-2 text-sm font-medium">Add note
            <textarea className={control} rows={4} maxLength={NOTE_MAX} value={body} onChange={(e) => { add.reset(); setBody(e.target.value); }} aria-describedby="note-help" />
          </label>
          <p id="note-help" className="mt-2 text-xs text-muted-foreground">Internal and visible to recruitment staff only. Notes cannot be edited or deleted; add a new note to correct one. {body.length}/{NOTE_MAX}</p>
          {add.error && <p role="alert" className="mt-2 text-sm text-destructive">{add.error.message}</p>}
          {add.isSuccess && <p role="status" className="mt-2 text-sm">Note added.</p>}
          <Button className="mt-4" type="submit" disabled={empty || add.isPending}>{add.isPending ? 'Saving…' : 'Add note'}</Button>
        </form>
      )}
    </Section>
  );
}
