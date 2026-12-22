// Data access for the recruiter workspace. Every call uses the signed-in staff member's own session;
// the database policies, column permissions and triggers decide what is returned or accepted.
import type { SupabaseClient } from '@supabase/supabase-js';
import type { Database } from '@/integrations/supabase/types';
import {
  APPLICATION_STATUSES, currentDocument, cvState, dayEnd, dayStart, isUuid, searchTokens,
  type ActivityRecord, type AppStatus, type ConsentRecord, type CvState, type DocumentState, type Filters,
} from './recruiter';

export interface PositionOption { id: string; title: string; reference: string; slug?: string }
// Fictional records of the hosted acceptance run are created under vacancies whose address starts with this prefix.
// They stay visible and labelled in the lists, and are left out of every counter.
export const TEST_SLUG_PREFIX = 'acceptance-test-';
export const isTestPosition = (p: PositionOption | null | undefined) => !!p?.slug?.startsWith(TEST_SLUG_PREFIX);
export type EraseReason = 'data_request' | 'consent_withdrawal' | 'manual';
export const ERASE_PROBLEMS: Record<string, string> = {
  forbidden: 'Only an Admin can erase an application.',
  files_remaining: 'The stored CV could not be confirmed as deleted, so nothing was anonymized. Please try again.',
  backup_pending: 'The backup copy of the CV could not be removed yet, so nothing was anonymized. Please try again later.',
  refused: 'The database refused the erasure. Nothing was anonymized.',
  ledger_unavailable: 'The backup store could not record this erasure, so nothing was changed. Please try again in a few minutes.',
  notice_unavailable: 'Neither the backup store nor the notice to the team mailbox could record this erasure, so nothing was changed. Please try again later.',
  unavailable: 'This application is not available.',
};
/** An erasure that was refused; `code` is the backend's reason (ERASE_PROBLEMS). */
export class EraseError extends Error { constructor(readonly code: string) { super(ERASE_PROBLEMS[code] ?? 'The erasure could not be completed. Please try again.'); } }
/** complete is false while anything outside the live systems is outstanding: the record in the backup store, or a CV backup copy still to be removed. */
export interface EraseOutcome { complete: boolean; recordPending: boolean; noticeSent: boolean }
/** Erasures whose record in the backup store is outstanding. While the store does not answer, every erasure since the last completed backup run is listed, as unconfirmed. */
export interface ErasureRecordStatus { store: 'available' | 'unavailable'; pending: Array<{ application_id: string | null; erased_at: string }> }
export type ErasureRecordState = 'stored' | 'pending' | 'unconfirmed';
export const erasureRecordState = (status: ErasureRecordStatus, applicationId: string): ErasureRecordState =>
  (!status.pending.some((p) => p.application_id === applicationId) ? 'stored' : status.store === 'available' ? 'pending' : 'unconfirmed');
export interface ApplicationRow {
  id: string; reference: string; status: string; source: string; submitted_at: string; anonymized: boolean;
  first_name: string | null; last_name: string | null; location: string | null;
  position: PositionOption | null; cv: CvState;
}
export interface DocumentMeta extends DocumentState { id: string; original_filename: string; detected_type: string; size_bytes: number; created_at: string }
export interface NoteRecord { id: string; body: string; author_user_id: string; created_at: string }
export interface ApplicationDetail {
  id: string; reference: string; status: string; source: string; language: string; match_status: string;
  submitted_at: string; updated_at: string; status_changed_at: string; anonymized_at: string | null; retention_until: string | null;
  first_name: string | null; last_name: string | null; email: string | null; phone: string | null; location: string | null;
  current_position: string | null; linkedin_url: string | null; comments: string | null;
  position: PositionOption | null;
  candidate: { id: string; retention_class: string; retention_until: string | null; talent_pool: boolean; merged: boolean; anonymized: boolean } | null;
  documents: DocumentMeta[]; notes: NoteRecord[]; events: ActivityRecord[]; consents: ConsentRecord[];
  related: Array<{ id: string; reference: string; status: string; submitted_at: string; position_title: string | null }>;
}
export interface ListResult { rows: ApplicationRow[]; total: number }
export interface RecruiterApi {
  positions(): Promise<PositionOption[]>;
  counts(): Promise<Record<AppStatus, number>>;
  list(filters: Filters, page: { status?: AppStatus; offset: number; limit: number }): Promise<ListResult>;
  detail(id: string): Promise<ApplicationDetail | null>;
  /** Changes the status only if it is still `from`; otherwise reports a conflict and changes nothing. */
  changeStatus(id: string, from: string, to: AppStatus): Promise<'ok' | 'conflict'>;
  addNote(id: string, body: string): Promise<void>;
  /** Authorizes one download of a released CV for the signed-in staff member and returns the file. Both steps are recorded. */
  downloadCv(documentId: string): Promise<{ file: Blob; filename: string }>;
  /** Admin only. Deletes the stored CV everywhere, then anonymizes the application. Cannot be undone. */
  /** duringBackupOutage: the Admin's decision to erase although the backup store cannot record it right now; it has no effect while the store answers. */
  erase(applicationId: string, reason: EraseReason, duringBackupOutage?: boolean): Promise<EraseOutcome>;
  /** Admin only, read-only. Which erasures still lack their record in the backup store. */
  erasureRecords(): Promise<ErasureRecordStatus>;
  /** Admin only. Records that the candidate withdrew the consent to be kept for future opportunities. */
  withdrawFutureConsent(applicationId: string): Promise<void>;
}

const failed = (what: string) => new Error(`${what} could not be loaded. Please try again.`);
const DOC_STATE = 'inspection_status,scan_status,released_at,deleted_at,created_at';
const LIST_COLUMNS = `id,reference,status,source,submitted_at,anonymized_at,submitted_first_name,submitted_last_name,submitted_location,position:careers_jobs(id,title,reference,slug),documents:careers_application_documents(${DOC_STATE})`;
const quote = (token: string) => `"*${token}*"`;

// Which CV rows count for each recruiter-facing label (same rules as cvState()).
type Rule = [column: string, operator: string, value: string];
function cvFilter(cv: CvState): Rule[] | null {
  const live: Rule = ['deleted_at', 'is', 'null'], held: Rule = ['released_at', 'is', 'null'];
  switch (cv) {
    case 'removed': return [['deleted_at', 'not.is', 'null']];
    case 'rejected': return [live, held, ['inspection_status', 'eq', 'rejected']];
    case 'quarantined': return [live, held, ['inspection_status', 'in', '(pending,passed)'], ['scan_status', 'in', '(infected,failed)']];
    case 'pending': return [live, held, ['inspection_status', 'eq', 'pending'], ['scan_status', 'in', '(pending,clean)']];
    case 'scanning': return [live, held, ['inspection_status', 'eq', 'passed'], ['scan_status', 'in', '(pending,clean)']];
    case 'available': return [live, ['released_at', 'not.is', 'null'], ['inspection_status', 'eq', 'passed'], ['scan_status', 'eq', 'clean']];
    default: return null;
  }
}

const STAFF_ENDPOINT = `${(import.meta.env['VITE_SUPABASE_URL'] as string | undefined) ?? ''}/functions/v1/careers-staff`;
const PUBLIC_KEY = (import.meta.env['VITE_SUPABASE_PUBLISHABLE_KEY'] as string | undefined) ?? '';

export function supabaseRecruiterApi(client: SupabaseClient<Database>): RecruiterApi {
  // Staff actions that need the backend: sent with the staff member's own session, which the backend verifies itself.
  const staff = async (body: Record<string, unknown>, timeoutMs: number): Promise<Response> => {
    const { data } = await client.auth.getSession();
    const session = data.session?.access_token;
    if (!session) throw new Error('Your session has ended. Please sign in again.');
    return fetch(STAFF_ENDPOINT, { method: 'POST', headers: { 'Content-Type': 'application/json', apikey: PUBLIC_KEY, Authorization: `Bearer ${session}` }, body: JSON.stringify(body), signal: AbortSignal.timeout(timeoutMs), cache: 'no-store', credentials: 'omit' });
  };
  const positions = async (): Promise<PositionOption[]> => {
    const { data, error } = await client.from('careers_jobs').select('id,title,reference,slug').order('title').limit(1000);
    if (error) throw failed('Positions');
    return data;
  };
  return {
    positions,
    // One counting request per status; no candidate information is read. Fictional acceptance-test records are not counted.
    async counts() {
      const results = await Promise.all(APPLICATION_STATUSES.map((status) => client.from('careers_applications').select('id,job:careers_jobs!inner(slug)', { count: 'exact', head: true }).eq('status', status).not('job.slug', 'like', `${TEST_SLUG_PREFIX}%`)));
      const totals = {} as Record<AppStatus, number>;
      APPLICATION_STATUSES.forEach((status, i) => {
        const result = results[i];
        if (!result || result.error || result.count === null) throw failed('Application counters');
        totals[status] = result.count;
      });
      return totals;
    },
    async list(filters, page) {
      if (filters.status && page.status && filters.status !== page.status) return { rows: [], total: 0 };
      const cv = filters.cv ? cvFilter(filters.cv) : null;
      const columns = filters.cv === 'none' ? `${LIST_COLUMNS},cvmatch:careers_application_documents(id)` : cv ? `${LIST_COLUMNS},cvmatch:careers_application_documents!inner(id)` : LIST_COLUMNS;
      let query = client.from('careers_applications').select(columns, { count: 'exact' });
      if (filters.cv === 'none') query = query.is('cvmatch', null);
      for (const [column, operator, value] of cv ?? []) query = query.filter(`cvmatch.${column}`, operator, value);
      const status = page.status ?? filters.status;
      if (status) query = query.eq('status', status);
      if (filters.jobId && isUuid(filters.jobId)) query = query.eq('job_id', filters.jobId);
      if (filters.source) query = query.eq('source', filters.source);
      const from = dayStart(filters.from), to = dayEnd(filters.to);
      if (from) query = query.gte('submitted_at', from);
      if (to) query = query.lte('submitted_at', to);
      const tokens = searchTokens(filters.search);
      if (tokens.length > 0) {
        const jobs = await positions();
        for (const token of tokens) {
          const lower = token.toLowerCase();
          const jobIds = jobs.filter((j) => j.title.toLowerCase().includes(lower)).slice(0, 100).map((j) => j.id);
          const parts = ['submitted_first_name', 'submitted_last_name', 'submitted_email', 'reference', 'submitted_location'].map((column) => `${column}.ilike.${quote(token)}`);
          if (jobIds.length > 0) parts.push(`job_id.in.(${jobIds.join(',')})`);
          query = query.or(parts.join(','));
        }
      }
      const { data, error, count } = await query.order('submitted_at', { ascending: false }).order('id', { ascending: false }).range(page.offset, page.offset + page.limit - 1);
      if (error) throw failed('Applications');
      type Raw = { id: string; reference: string; status: string; source: string; submitted_at: string; anonymized_at: string | null; submitted_first_name: string | null; submitted_last_name: string | null; submitted_location: string | null; position: PositionOption | null; documents: DocumentState[] | null };
      const rows = (data as unknown as Raw[]).map((r): ApplicationRow => ({
        id: r.id, reference: r.reference, status: r.status, source: r.source, submitted_at: r.submitted_at, anonymized: !!r.anonymized_at,
        first_name: r.submitted_first_name, last_name: r.submitted_last_name, location: r.submitted_location, position: r.position, cv: cvState(currentDocument(r.documents)),
      }));
      return { rows, total: count ?? rows.length };
    },
    // A record that does not exist and a record the caller may not read both come back as "not available".
    async detail(id) {
      if (!isUuid(id)) return null;
      const main = await client.from('careers_applications')
        .select('id,reference,status,source,language,match_status,submitted_at,updated_at,status_changed_at,anonymized_at,retention_until,candidate_id,submitted_first_name,submitted_last_name,submitted_email,submitted_phone,submitted_location,submitted_position,submitted_linkedin_url,comments,position:careers_jobs(id,title,reference,slug),candidate:careers_candidates!careers_applications_candidate_id_fkey(id,retention_class,retention_until,talent_pool,merged_into,anonymized_at)')
        .eq('id', id).maybeSingle();
      if (main.error) throw failed('This application');
      if (!main.data) return null;
      type Candidate = { id: string; retention_class: string; retention_until: string | null; talent_pool: boolean; merged_into: string | null; anonymized_at: string | null };
      const a = main.data as unknown as Omit<typeof main.data, 'position' | 'candidate'> & { position: PositionOption | null; candidate: Candidate | null };
      const consentScope = a.candidate_id ? `application_id.eq.${id},candidate_id.eq.${a.candidate_id}` : `application_id.eq.${id}`;
      const [documents, notes, events, consents, related] = await Promise.all([
        client.from('careers_application_documents').select(`id,original_filename,detected_type,size_bytes,${DOC_STATE}`).eq('application_id', id).order('created_at', { ascending: false }),
        client.from('careers_application_notes').select('id,body,author_user_id,created_at').eq('application_id', id).order('created_at').limit(500),
        client.from('careers_application_events').select('id,event_type,detail,actor_user_id,created_at').eq('application_id', id).order('created_at', { ascending: false }).limit(300),
        client.from('careers_consents').select('purpose,action,recorded_at,provenance,notice:careers_privacy_notices(version)').or(consentScope).order('recorded_at').limit(200),
        a.candidate_id
          ? client.from('careers_applications').select('id,reference,status,submitted_at,position:careers_jobs(title)').eq('candidate_id', a.candidate_id).neq('id', id).order('submitted_at', { ascending: false }).limit(50)
          : Promise.resolve({ data: [], error: null }),
      ]);
      if (documents.error || notes.error || events.error || consents.error || related.error) throw failed('This application');
      return {
        id: a.id, reference: a.reference, status: a.status, source: a.source, language: a.language, match_status: a.match_status,
        submitted_at: a.submitted_at, updated_at: a.updated_at, status_changed_at: a.status_changed_at, anonymized_at: a.anonymized_at, retention_until: a.retention_until,
        first_name: a.submitted_first_name, last_name: a.submitted_last_name, email: a.submitted_email, phone: a.submitted_phone, location: a.submitted_location,
        current_position: a.submitted_position, linkedin_url: a.submitted_linkedin_url, comments: a.comments, position: a.position,
        candidate: a.candidate ? { id: a.candidate.id, retention_class: a.candidate.retention_class, retention_until: a.candidate.retention_until, talent_pool: a.candidate.talent_pool, merged: !!a.candidate.merged_into, anonymized: !!a.candidate.anonymized_at } : null,
        documents: documents.data, notes: notes.data, events: events.data,
        consents: (consents.data as unknown as Array<{ purpose: string; action: string; recorded_at: string; provenance: string; notice: { version: string } | null }>).map((c) => ({ purpose: c.purpose, action: c.action, recorded_at: c.recorded_at, provenance: c.provenance, notice_version: c.notice?.version ?? null })),
        related: (related.data as unknown as Array<{ id: string; reference: string; status: string; submitted_at: string; position: { title: string } | null }>).map((r) => ({ id: r.id, reference: r.reference, status: r.status, submitted_at: r.submitted_at, position_title: r.position?.title ?? null })),
      };
    },
    // The update names the status the screen was showing. If someone else changed it first, no row matches and nothing is overwritten.
    // The database trigger checks the role and records the history entry; this code writes no history itself.
    async changeStatus(id, from, to) {
      const { data, error } = await client.from('careers_applications').update({ status: to }).eq('id', id).eq('status', from).select('id');
      if (error) throw new Error('The status could not be changed. Your role may not allow this change.');
      return data.length === 1 ? 'ok' : 'conflict';
    },
    async addNote(id, body) {
      const { error } = await client.from('careers_application_notes').insert({ application_id: id, body: body.trim() } as never);
      if (error) throw new Error('The note could not be saved. Please try again.');
    },
    async downloadCv(documentId) {
      const problem = new Error('The CV could not be downloaded. It may no longer be available. Please try again.');
      let res: Response;
      try {
        const granted = await staff({ action: 'grant', document_id: documentId }, 20_000);
        const body = (await granted.json().catch(() => null)) as { ok?: boolean; token?: string } | null;
        if (!granted.ok || !body?.ok || typeof body.token !== 'string') throw problem;
        res = await staff({ action: 'download', token: body.token }, 120_000);
      } catch (e) { throw e instanceof Error && e.message.startsWith('Your session') ? e : problem; }
      if (!res.ok || !(res.headers.get('content-type') ?? '').startsWith('application/pdf')) throw problem;
      const name = /filename="([A-Za-z0-9._-]{1,80})"/.exec(res.headers.get('content-disposition') ?? '')?.[1] ?? 'CV.pdf';
      return { file: await res.blob(), filename: name };
    },
    async erase(applicationId, reason, duringBackupOutage) {
      let res: Response;
      try { res = await staff({ action: 'erase', application_id: applicationId, reason, ...(duringBackupOutage ? { backup_outage: 'acknowledged' } : {}) }, 120_000); } catch (e) { throw e instanceof Error && e.message.startsWith('Your session') ? e : new Error('The erasure could not be completed. Please try again.'); }
      const body = (await res.json().catch(() => null)) as { ok?: boolean; code?: string; complete?: boolean; backup_record?: string; notice?: string } | null;
      if (!res.ok || !body?.ok) throw new EraseError(body?.code ?? '');
      return { complete: body.complete === true, recordPending: body.backup_record === 'pending', noticeSent: body.notice === 'sent' };   // anything but an explicit "complete" is not complete
    },
    async erasureRecords() {
      const problem = new Error('The state of the erasure records could not be loaded. Please try again.');
      let res: Response;
      try { res = await staff({ action: 'erasure_records' }, 30_000); } catch (e) { throw e instanceof Error && e.message.startsWith('Your session') ? e : problem; }
      const body = (await res.json().catch(() => null)) as { ok?: boolean; store?: string; pending?: unknown } | null;
      if (!res.ok || !body?.ok || !Array.isArray(body.pending)) throw problem;
      const pending = body.pending.flatMap((p) => { const r = p as { application_id?: unknown; erased_at?: unknown }; return typeof r.erased_at === 'string' ? [{ application_id: typeof r.application_id === 'string' ? r.application_id : null, erased_at: r.erased_at }] : []; });
      return { store: body.store === 'available' ? 'available' : 'unavailable', pending };
    },
    // Written with the Admin's own session: the database accepts only a withdrawal, recorded by staff, from an Admin,
    // stamps who recorded it and adds the history entry. The retention date is recalculated by the daily retention run.
    async withdrawFutureConsent(applicationId) {
      const problem = new Error('The withdrawal could not be recorded. Your role may not allow this change.');
      const app = await client.from('careers_applications').select('id,candidate_id,language').eq('id', applicationId).maybeSingle();
      if (app.error || !app.data) throw problem;
      const scope = app.data.candidate_id ? `application_id.eq.${applicationId},candidate_id.eq.${app.data.candidate_id}` : `application_id.eq.${applicationId}`;
      const last = await client.from('careers_consents').select('action,notice_id,language').eq('purpose', 'talent_pool').or(scope).order('recorded_at', { ascending: false }).limit(1);
      const latest = last.data?.[0];
      if (last.error || !latest || latest.action !== 'granted') throw new Error('No consent for future opportunities is in force for this application.');
      const { error } = await client.from('careers_consents').insert({ application_id: applicationId, candidate_id: app.data.candidate_id, purpose: 'talent_pool', action: 'withdrawn', notice_id: latest.notice_id, language: latest.language, provenance: 'staff_recorded' } as never);
      if (error) throw problem;
    },
  };
}
