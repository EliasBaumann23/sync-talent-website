// Recruiter workspace rules shared by the Table, Kanban and detail views. Pure functions only; no data access.
// The database decides what is allowed; everything here is a usability aid.

export const APPLICATION_STATUSES = ['new', 'in_review', 'shortlisted', 'interview', 'hired', 'rejected', 'withdrawn'] as const;
export type AppStatus = (typeof APPLICATION_STATUSES)[number];
export const OPEN_STATUSES: readonly AppStatus[] = ['new', 'in_review', 'shortlisted', 'interview'];
export const COUNTER_STATUSES: readonly AppStatus[] = ['new', 'in_review', 'shortlisted', 'interview', 'hired'];
export const statusLabels: Record<AppStatus, string> = { new: 'New', in_review: 'In Review', shortlisted: 'Shortlisted', interview: 'Interview', hired: 'Hired', rejected: 'Rejected', withdrawn: 'Withdrawn' };
export const SOURCES = ['web_form', 'historical_import', 'manual'] as const;
export const sourceLabels: Record<string, string> = { web_form: 'Web form', historical_import: 'Historical import', manual: 'Manual entry' };

export function isStatus(value: unknown): value is AppStatus {
  return typeof value === 'string' && (APPLICATION_STATUSES as readonly string[]).includes(value);
}
export function statusLabel(value: string): string {
  return isStatus(value) ? statusLabels[value] : 'Unknown';
}
export function sourceLabel(value: string): string {
  return sourceLabels[value] ?? 'Other';
}
export const isOpen = (status: string) => (OPEN_STATUSES as readonly string[]).includes(status);

export interface Transition { to: AppStatus; confirm: boolean }
// Mirrors the installed database rule: Editors move applications between open stages only;
// Admins may also set Hired, Rejected, Withdrawn and reopen. Those always need confirmation.
export function statusTransitions(role: string, status: string, anonymized: boolean): Transition[] {
  if (anonymized || !isStatus(status) || (role !== 'admin' && role !== 'editor')) return [];
  return APPLICATION_STATUSES.filter((to) => to !== status)
    .filter((to) => role === 'admin' || (isOpen(status) && isOpen(to)))
    .map((to) => ({ to, confirm: !isOpen(to) || !isOpen(status) }));
}

// ---- CV security indicator ----
export interface DocumentState { inspection_status: string; scan_status: string; released_at: string | null; deleted_at: string | null; created_at?: string }
export const CV_STATES = ['pending', 'scanning', 'available', 'quarantined', 'rejected', 'removed'] as const;
export type CvState = (typeof CV_STATES)[number] | 'unavailable' | 'none';
export const cvLabels: Record<CvState, string> = { pending: 'Pending inspection', scanning: 'Scanning', available: 'Available', quarantined: 'Quarantined', rejected: 'Rejected', removed: 'Removed', unavailable: 'Unavailable', none: 'No CV' };

// The CV shown for an application is the one that has not been removed; otherwise the most recent removed one.
export function currentDocument<T extends DocumentState>(documents: readonly T[] | null | undefined): T | null {
  const list = [...(documents ?? [])].sort((a, b) => (b.created_at ?? '').localeCompare(a.created_at ?? ''));
  return list.find((d) => !d.deleted_at) ?? list[0] ?? null;
}
// "Available" only when the inspection passed, the scan is clean and the release is recorded.
// Any value or combination this code does not know is treated as unavailable.
export function cvState(doc: DocumentState | null | undefined): CvState {
  if (!doc) return 'none';
  if (doc.deleted_at) return 'removed';
  const inspection = doc.inspection_status, scan = doc.scan_status;
  if (!['pending', 'passed', 'rejected'].includes(inspection) || !['pending', 'clean', 'infected', 'failed'].includes(scan)) return 'unavailable';
  const cleared = inspection === 'passed' && scan === 'clean';
  if (doc.released_at && !cleared) return 'unavailable';
  if (inspection === 'rejected') return 'rejected';
  if (scan === 'infected' || scan === 'failed') return 'quarantined';
  if (inspection === 'pending') return 'pending';
  return cleared && doc.released_at ? 'available' : 'scanning';
}

// ---- Search and filters ----
export interface Filters { search: string; jobId: string; status: AppStatus | ''; source: string; from: string; to: string; cv: CvState | '' }
export const emptyFilters: Filters = { search: '', jobId: '', status: '', source: '', from: '', to: '', cv: '' };
export const hasFilters = (f: Filters) => Object.values(f).some((v) => v !== '');
// Up to five words; characters with a special meaning in the database search are removed.
export function searchTokens(search: string): string[] {
  return search.replace(/[%*\\"]/g, ' ').split(/\s+/).map((t) => t.slice(0, 60)).filter(Boolean).slice(0, 5);
}
// Local day boundaries, sent as exact instants.
export function dayStart(day: string): string | null {
  const d = new Date(`${day}T00:00:00`);
  return day && Number.isFinite(d.getTime()) ? d.toISOString() : null;
}
export function dayEnd(day: string): string | null {
  const d = new Date(`${day}T23:59:59.999`);
  return day && Number.isFinite(d.getTime()) ? d.toISOString() : null;
}

// ---- Display helpers ----
export function candidateName(first: string | null, last: string | null, anonymized: boolean): string {
  if (anonymized) return 'Anonymized applicant';
  return [first, last].map((part) => (part ?? '').trim()).filter(Boolean).join(' ') || 'Name not provided';
}
export function formatBytes(bytes: number): string {
  return bytes >= 1_048_576 ? `${(bytes / 1_048_576).toFixed(1)} MB` : `${Math.max(1, Math.round(bytes / 1024))} KB`;
}
export const isUuid = (value: string) => /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(value);
// Only a plain https LinkedIn profile address becomes a link; anything else is shown as text.
export function safeProfileLink(value: string | null | undefined): string | null {
  if (!value) return null;
  try {
    const url = new URL(value);
    const host = url.hostname.toLowerCase();
    return url.protocol === 'https:' && !url.username && !url.password && (host === 'linkedin.com' || host.endsWith('.linkedin.com')) ? url.href : null;
  } catch {
    return null;
  }
}

// ---- Consent ----
export interface ConsentRecord { purpose: string; action: string; recorded_at: string; provenance: string; notice_version: string | null }
export type ConsentState = 'granted' | 'declined' | 'withdrawn' | 'not_recorded';
export const consentLabels: Record<ConsentState, string> = { granted: 'Granted', declined: 'Declined', withdrawn: 'Withdrawn', not_recorded: 'Not recorded' };
// The latest record for the purpose decides. No record means "not recorded": consent is never inferred.
export function consentSummary(records: readonly ConsentRecord[], purpose: 'recruitment' | 'talent_pool'): { state: ConsentState; latest: ConsentRecord | null; history: ConsentRecord[] } {
  const history = records.filter((r) => r.purpose === purpose).sort((a, b) => a.recorded_at.localeCompare(b.recorded_at));
  const latest = history[history.length - 1] ?? null;
  const state: ConsentState = latest && (latest.action === 'granted' || latest.action === 'declined' || latest.action === 'withdrawn') ? latest.action : 'not_recorded';
  return { state, latest, history };
}

// ---- Activity ----
export interface ActivityRecord { id: string; event_type: string; detail: unknown; actor_user_id: string | null; created_at: string }
const eventLabels: Record<string, string> = {
  submitted: 'Application received', status_changed: 'Status changed', note_added: 'Note added', note_redacted: 'Note redacted',
  anonymized: 'Application anonymized', match_suggested: 'Possible existing candidate identified', match_confirmed: 'Candidate match confirmed', match_rejected: 'Candidate match rejected', match_new: 'New candidate record',
  consent_granted: 'Consent granted', consent_declined: 'Consent declined', consent_withdrawn: 'Consent withdrawn',
  document_received: 'CV received', document_inspection_passed: 'CV inspection passed', document_inspection_rejected: 'CV inspection rejected',
  document_scan_clean: 'CV scan clean', document_scan_infected: 'CV scan found a threat', document_scan_failed: 'CV scan could not be completed', document_scan_pending: 'CV scan queued again',
  document_released: 'CV released to staff', document_deleted: 'CV removed', cv_download_authorized: 'CV download authorized', cv_download_started: 'CV download started',
  candidate_created: 'Candidate record created', candidate_updated: 'Candidate record updated', candidate_anonymized: 'Candidate anonymized', candidate_merged: 'Candidate records merged',
  data_request_opened: 'Privacy request opened', data_request_in_progress: 'Privacy request in progress', data_request_completed: 'Privacy request completed', data_request_rejected: 'Privacy request rejected',
};
// Shows the recorded event only. Of the technical detail, only the previous/new status and the consent purpose are displayed.
export function describeEvent(event: ActivityRecord): { title: string; note: string | null } {
  const detail = event.detail && typeof event.detail === 'object' ? (event.detail as Record<string, unknown>) : {};
  const title = eventLabels[event.event_type] ?? event.event_type.replace(/_/g, ' ').replace(/^./, (c) => c.toUpperCase());
  let note: string | null = null;
  if (event.event_type === 'status_changed' && isStatus(detail['from']) && isStatus(detail['to'])) note = `${statusLabels[detail['from']]} → ${statusLabels[detail['to']]}`;
  else if (event.event_type.startsWith('consent_') && typeof detail['purpose'] === 'string') note = detail['purpose'] === 'talent_pool' ? 'Future opportunities' : 'Recruitment';
  else if (event.event_type === 'submitted' && typeof detail['source'] === 'string') note = sourceLabel(detail['source']);
  return { title, note };
}
export function actorLabel(actor: string | null, me: string): string {
  return actor === null ? 'System' : actor === me ? 'You' : 'Another staff member';
}
export const formatDate = (value: string) => new Date(value).toLocaleDateString('en-US', { year: 'numeric', month: 'short', day: 'numeric' });
export const formatDateTime = (value: string) => new Date(value).toLocaleString('en-US', { year: 'numeric', month: 'short', day: 'numeric', hour: '2-digit', minute: '2-digit' });
