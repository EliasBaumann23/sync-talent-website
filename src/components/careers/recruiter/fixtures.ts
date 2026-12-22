// FICTIONAL DATA for the development-only preview. Loaded only by the dev server; never part of a published build,
// never written to any database. The role rules below imitate the database for demonstration; they prove nothing about it.
import {
  APPLICATION_STATUSES, currentDocument, cvState, dayEnd, dayStart, isOpen, searchTokens,
  type AppStatus, type DocumentState, type Filters,
} from '@/lib/careers/recruiter';
import type { ApplicationDetail, ApplicationRow, DocumentMeta, RecruiterApi } from '@/lib/careers/recruiter-data';

export const FIXTURE_ADMIN = '00000000-0000-4000-8000-00000000000a';
export const FIXTURE_EDITOR = '00000000-0000-4000-8000-00000000000e';
const positions = [
  { id: '00000000-0000-4000-8000-000000000101', title: 'Plant Director (Fictional)', reference: 'ST-TEST-0001' },
  { id: '00000000-0000-4000-8000-000000000102', title: 'Sales Engineer (Fictional)', reference: 'ST-TEST-0002' },
  { id: '00000000-0000-4000-8000-000000000103', title: 'Finance Controller (Fictional)', reference: 'ST-TEST-0003' },
];
const first = ['Ana', 'Bruno', 'Carla', 'Diego', 'Elena', 'Fabio', 'Gabriela', 'Hugo', 'Irene', 'Jorge', 'Zoë', 'Søren', '李'];
const last = ['Ejemplo', 'Sample', 'Prueba', 'Fictício', 'Testfall', "O'Example", 'Muster-Beispiel', '示例'];
const places = ['Testville, MX', 'Ciudad de Prueba, MX', 'Sampleton, US', 'Musterstadt, DE'];
const statuses: AppStatus[] = ['new', 'new', 'new', 'in_review', 'new', 'shortlisted', 'new', 'interview', 'in_review', 'hired', 'new', 'rejected', 'withdrawn'];
const docStates: Array<Partial<DocumentState> | null> = [
  { inspection_status: 'passed', scan_status: 'clean', released_at: '2099-01-02T10:00:00Z' },
  { inspection_status: 'pending', scan_status: 'pending' },
  { inspection_status: 'passed', scan_status: 'pending' },
  { inspection_status: 'passed', scan_status: 'infected' },
  { inspection_status: 'rejected', scan_status: 'pending' },
  { inspection_status: 'passed', scan_status: 'clean', deleted_at: '2099-01-03T10:00:00Z' },
  { inspection_status: 'mystery', scan_status: 'clean' },
  { inspection_status: 'passed', scan_status: 'failed' },
  null,
];
const uuid = (n: number) => `00000000-0000-4000-8000-${String(n).padStart(12, '0')}`;
const day = (n: number, hour = 9) => new Date(Date.UTC(2099, 0, 1 + n, hour)).toISOString();

function build(): ApplicationDetail[] {
  const apps: ApplicationDetail[] = [];
  for (let i = 0; i < 38; i++) {
    const status = statuses[i % statuses.length] ?? 'new';
    const position = positions[i % positions.length] ?? null;
    const anonymized = i === 11;
    const submitted = day(40 - i);
    const state = docStates[i % docStates.length];
    const documents: DocumentMeta[] = state ? [{ id: uuid(5000 + i), original_filename: `fictional-cv-${i + 1}.pdf`, detected_type: 'pdf', size_bytes: 180_000 + i * 41_000, inspection_status: 'pending', scan_status: 'pending', released_at: null, deleted_at: null, created_at: submitted, ...state }] : [];
    const consent = (purpose: string, action: string, at: string) => ({ purpose, action, recorded_at: at, provenance: action === 'withdrawn' ? 'staff_recorded' : 'web_form', notice_version: 'TEST-0' });
    const consents = i % 4 === 3 ? [] : [consent('recruitment', 'granted', submitted), ...(i % 4 === 0 ? [consent('talent_pool', 'granted', submitted)] : i % 4 === 1 ? [consent('talent_pool', 'declined', submitted)] : [consent('talent_pool', 'granted', submitted), consent('talent_pool', 'withdrawn', day(41 - i))])];
    const candidateId = i === 1 || i === 20 ? uuid(9001) : uuid(9100 + i);
    apps.push({
      id: uuid(1000 + i), reference: `APP-TEST-${String(i + 1).padStart(4, '0')}`, status, source: i % 9 === 8 ? 'manual' : i % 7 === 6 ? 'historical_import' : 'web_form', language: i % 2 ? 'es' : 'en', match_status: i === 5 ? 'suggested' : 'new',
      submitted_at: submitted, updated_at: submitted, status_changed_at: submitted, anonymized_at: anonymized ? day(45) : null, retention_until: i % 5 === 0 ? day(400) : null,
      first_name: anonymized ? null : first[i % first.length] ?? null, last_name: anonymized ? null : last[i % last.length] ?? null,
      email: anonymized ? null : `fictional.candidate${i + 1}@example.invalid`, phone: anonymized ? null : `+52 55 5550 ${String(1000 + i)}`, location: anonymized ? null : places[i % places.length] ?? null,
      current_position: anonymized ? null : 'Fictional current role', linkedin_url: anonymized ? null : i % 3 === 0 ? 'https://www.linkedin.com/in/fictional-profile' : i % 3 === 1 ? 'javascript:alert(1)' : null,
      comments: anonymized ? null : i % 2 ? 'Fictional comment.\nSecond line with <b>markup that must show as text</b>.' : null,
      position, candidate: i === 5 || anonymized ? null : { id: candidateId, retention_class: i % 4 === 0 ? 'talent_pool' : 'recruitment', retention_until: null, talent_pool: i % 4 === 0, merged: i === 9, anonymized: false },
      documents, consents,
      notes: i % 3 === 0 ? [{ id: uuid(7000 + i), body: 'Fictional note: first conversation scheduled.', author_user_id: FIXTURE_EDITOR, created_at: day(41 - i) }] : [],
      events: [
        ...(status !== 'new' ? [{ id: uuid(8500 + i), event_type: 'status_changed', detail: { from: 'new', to: status }, actor_user_id: isOpen(status) ? FIXTURE_EDITOR : FIXTURE_ADMIN, created_at: day(41 - i) }] : []),
        ...(documents.length ? [{ id: uuid(8300 + i), event_type: 'document_received', detail: { document_id: 'hidden' }, actor_user_id: null, created_at: submitted }] : []),
        { id: uuid(8000 + i), event_type: 'submitted', detail: { source: 'web_form', match_status: 'new' }, actor_user_id: null, created_at: submitted },
      ],
      related: [],
    });
  }
  return apps;
}

const toRow = (a: ApplicationDetail): ApplicationRow => ({ id: a.id, reference: a.reference, status: a.status, source: a.source, submitted_at: a.submitted_at, anonymized: !!a.anonymized_at, first_name: a.first_name, last_name: a.last_name, location: a.location, position: a.position, cv: cvState(currentDocument(a.documents)) });

function matches(a: ApplicationDetail, f: Filters, status: AppStatus | undefined): boolean {
  if (status && a.status !== status) return false;
  if (f.status && a.status !== f.status) return false;
  if (f.jobId && a.position?.id !== f.jobId) return false;
  if (f.source && a.source !== f.source) return false;
  const from = dayStart(f.from), to = dayEnd(f.to);
  if (from && a.submitted_at < from) return false;
  if (to && a.submitted_at > to) return false;
  if (f.cv && cvState(currentDocument(a.documents)) !== f.cv) return false;
  return searchTokens(f.search).every((token) => [a.first_name, a.last_name, a.email, a.reference, a.location, a.position?.title].some((v) => (v ?? '').toLowerCase().includes(token.toLowerCase())));
}

export interface FixtureOptions { role: string; empty: boolean; conflictNext: () => boolean }
export function fixtureApi({ role, empty, conflictNext }: FixtureOptions): RecruiterApi {
  const apps = empty ? [] : build();
  const me = role === 'admin' ? FIXTURE_ADMIN : FIXTURE_EDITOR;
  const pause = () => new Promise((resolve) => setTimeout(resolve, 250));
  let counter = 0;
  const pendingRecords: Array<{ application_id: string | null; erased_at: string }> = [];
  return {
    async positions() { await pause(); return positions; },
    async counts() {
      await pause();
      return Object.fromEntries(APPLICATION_STATUSES.map((s) => [s, apps.filter((a) => a.status === s).length])) as Record<AppStatus, number>;
    },
    async list(filters, page) {
      await pause();
      const found = apps.filter((a) => matches(a, filters, page.status)).sort((a, b) => b.submitted_at.localeCompare(a.submitted_at) || b.id.localeCompare(a.id));
      return { rows: found.slice(page.offset, page.offset + page.limit).map(toRow), total: found.length };
    },
    async detail(id) {
      await pause();
      const app = apps.find((a) => a.id === id);
      if (!app) return null;
      const related = app.candidate ? apps.filter((a) => a.id !== id && a.candidate?.id === app.candidate?.id).map((a) => ({ id: a.id, reference: a.reference, status: a.status, submitted_at: a.submitted_at, position_title: a.position?.title ?? null })) : [];
      return { ...app, related, notes: [...app.notes], events: [...app.events] };
    },
    async changeStatus(id, from, to) {
      await pause();
      const app = apps.find((a) => a.id === id);
      if (!app) return 'conflict';
      const now = new Date().toISOString();
      if (conflictNext() && app.status === from) {
        // Imitates a colleague changing the same application a moment earlier.
        const other = from === 'in_review' ? 'shortlisted' : 'in_review';
        app.events.unshift({ id: uuid(60000 + ++counter), event_type: 'status_changed', detail: { from, to: other }, actor_user_id: FIXTURE_ADMIN === me ? FIXTURE_EDITOR : FIXTURE_ADMIN, created_at: now });
        app.status = other;
      }
      if (app.status !== from) return 'conflict';
      if (app.anonymized_at || (role !== 'admin' && !(isOpen(from) && isOpen(to)))) throw new Error('The status could not be changed. Your role may not allow this change.');
      app.status = to; app.updated_at = now; app.status_changed_at = now;
      app.events.unshift({ id: uuid(60000 + ++counter), event_type: 'status_changed', detail: { from, to }, actor_user_id: me, created_at: now });
      return 'ok';
    },
    async addNote(id, body) {
      await pause();
      const app = apps.find((a) => a.id === id);
      if (!app || !body.trim()) throw new Error('The note could not be saved. Please try again.');
      const now = new Date().toISOString();
      app.notes.push({ id: uuid(70000 + ++counter), body: body.trim(), author_user_id: me, created_at: now });
      app.events.unshift({ id: uuid(60000 + ++counter), event_type: 'note_added', detail: { note_id: 'hidden' }, actor_user_id: me, created_at: now });
    },
    async downloadCv(documentId) {
      await pause();
      const app = apps.find((a) => a.documents.some((d) => d.id === documentId));
      const doc = app?.documents.find((d) => d.id === documentId);
      if (!app || !doc || app.anonymized_at || cvState(doc) !== 'available') throw new Error('The CV could not be downloaded. It may no longer be available. Please try again.');
      const now = new Date().toISOString();
      app.events.unshift({ id: uuid(60000 + ++counter), event_type: 'cv_download_started', detail: {}, actor_user_id: me, created_at: now }, { id: uuid(60000 + ++counter), event_type: 'cv_download_authorized', detail: {}, actor_user_id: me, created_at: now });
      return { file: new Blob(['%PDF-1.4\n% FICTIONAL preview document\n%%EOF\n'], { type: 'application/pdf' }), filename: `CV-${app.reference}.pdf` };
    },
    async erase(id, _reason, duringBackupOutage) {
      await pause();
      const app = apps.find((a) => a.id === id);
      if (role !== 'admin') throw new Error('Only an Admin can erase an application.');
      // Preview only: the option of the dialog stands for an outage, so that the "not complete" state can be seen.
      const outcome = duringBackupOutage ? { complete: false, recordPending: true, noticeSent: true } : { complete: true, recordPending: false, noticeSent: false };
      if (!app || app.anonymized_at) return outcome;
      if (duringBackupOutage) pendingRecords.push({ application_id: id, erased_at: new Date().toISOString() });
      const now = new Date().toISOString();
      Object.assign(app, { anonymized_at: now, updated_at: now, first_name: null, last_name: null, email: null, phone: null, location: null, current_position: null, linkedin_url: null, comments: null, notes: [] });
      app.documents.forEach((d) => { d.deleted_at ??= now; d.original_filename = 'removed'; });
      app.events.unshift({ id: uuid(60000 + ++counter), event_type: 'anonymized', detail: {}, actor_user_id: me, created_at: now });
      return outcome;
    },
    async erasureRecords() {
      await pause();
      if (role !== 'admin') throw new Error('Only an Admin can see the erasure records.');
      return { store: 'available', pending: [...pendingRecords] };
    },
    async withdrawFutureConsent(id) {
      await pause();
      const app = apps.find((a) => a.id === id);
      if (role !== 'admin' || !app) throw new Error('The withdrawal could not be recorded. Your role may not allow this change.');
      const now = new Date().toISOString();
      app.consents.push({ purpose: 'talent_pool', action: 'withdrawn', recorded_at: now, provenance: 'staff_recorded', notice_version: app.consents.find((c) => c.purpose === 'talent_pool')?.notice_version ?? null });
      app.events.unshift({ id: uuid(60000 + ++counter), event_type: 'consent_withdrawn', detail: { purpose: 'talent_pool' }, actor_user_id: me, created_at: now });
    },
  };
}
