-- PROPOSAL ONLY — DO NOT RUN WITHOUT ELIAS'S EXPLICIT APPROVAL OF THIS SQL.
-- Candidate applications, Migration A, revision 4 (17 Dec 2026): additive structure only.
-- Creates 15 new careers_* tables, 1 restricted NOLOGIN role, 13 functions and their triggers.
-- Revision 4 makes the targeted corrections from Elias's independent review of revision 3:
--  1. PDF inspection and malware scanning are recorded separately; both must succeed before release; a new document
--     always starts in quarantine with both checks pending (guard now also runs on INSERT); results are final.
--  2. A download grant is re-validated when it is used: same signed-in staff member, still active, document still
--     clean, released and undeleted, not expired, not used before. Only the staff member's own session can use it.
--  3. service_role receives explicit per-table privileges instead of ALL: no TRUNCATE, REFERENCES or TRIGGER anywhere,
--     no write on the activity history, and append-only tables also refuse TRUNCATE by trigger.
--  4. The activity writer records every significant change in an update as its own event.
--  5. A note can be overwritten only with the fixed redaction marker, only for an anonymized application that has an
--     erasure ledger entry; the redaction is recorded without the original text.
-- No scanning provider is named anywhere in this schema.
-- Hosted Supabase note: schema public carries default privileges that give anon and authenticated full rights on every new
-- table and function. Every object below is therefore explicitly revoked, and the final block fails the whole transaction
-- if any anonymous privilege is left.
-- Does NOT alter, drop or replace any existing table, function, policy, trigger, role, bucket or setting.
-- Deliberately fails on any name collision (no IF NOT EXISTS / OR REPLACE / DROP).
-- The only data written is one configuration row (provisional retention periods: 12 and 24 months).
BEGIN;

-- 1. Restricted owner for the append-only activity writer (cannot log in, cannot be assumed after this transaction).
CREATE ROLE sync_careers_app_audit_writer NOLOGIN NOINHERIT NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS;
GRANT sync_careers_app_audit_writer TO CURRENT_USER;              -- temporary, revoked below
GRANT USAGE, CREATE ON SCHEMA public TO sync_careers_app_audit_writer; -- CREATE is temporary, revoked below

-- 2. Caller identity from the verified request token. Same logic as the installed auth.uid(), without touching schema auth.
CREATE FUNCTION public.careers_actor() RETURNS uuid LANGUAGE sql STABLE SET search_path = pg_catalog AS $$
 SELECT coalesce(nullif(pg_catalog.current_setting('request.jwt.claim.sub', true), ''),
                 (nullif(pg_catalog.current_setting('request.jwt.claims', true), '')::jsonb ->> 'sub'))::uuid
$$;
REVOKE ALL ON FUNCTION public.careers_actor() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.careers_actor() TO authenticated, service_role;

-- 3. Tables -------------------------------------------------------------------------------------

-- Privacy notice versions (append-only). The approved bilingual text is supplied before launch.
CREATE TABLE public.careers_privacy_notices (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 version text NOT NULL CHECK (version ~ '^[A-Za-z0-9._-]{1,40}$'),
 language text NOT NULL CHECK (language IN ('en','es')),
 effective_from timestamptz NOT NULL,
 content_sha256 text NOT NULL CHECK (content_sha256 ~ '^[0-9a-f]{64}$'),
 public_url text NOT NULL CHECK (public_url ~ '^https://'),
 created_at timestamptz NOT NULL DEFAULT now(), created_by uuid,
 UNIQUE (version, language)
);

-- Configurable retention periods (single row). Provisional values, subject to legal review.
CREATE TABLE public.careers_retention_settings (
 id boolean PRIMARY KEY DEFAULT true CHECK (id),
 recruitment_months integer NOT NULL DEFAULT 12 CHECK (recruitment_months BETWEEN 1 AND 120),
 talent_pool_months integer NOT NULL DEFAULT 24 CHECK (talent_pool_months BETWEEN 1 AND 120),
 updated_at timestamptz NOT NULL DEFAULT now(), updated_by uuid
);
INSERT INTO public.careers_retention_settings (id) VALUES (true);

-- Candidate identities. Never written by an anonymous submission that matches an existing person.
CREATE TABLE public.careers_candidates (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 first_name text CHECK (char_length(first_name) <= 100),
 last_name text CHECK (char_length(last_name) <= 100),
 email text CHECK (char_length(email) <= 255),
 email_normalized text,
 phone text CHECK (char_length(phone) <= 40),
 phone_normalized text,
 current_location text CHECK (char_length(current_location) <= 160),
 current_position text CHECK (char_length(current_position) <= 160),
 linkedin_url text CHECK (char_length(linkedin_url) <= 300),
 preferred_language text NOT NULL DEFAULT 'en' CHECK (preferred_language IN ('en','es')),
 identity_verified boolean NOT NULL DEFAULT false,
 talent_pool boolean NOT NULL DEFAULT false,
 -- Future Atlas Talent: where the record came from and under which retention class it is held.
 source text NOT NULL DEFAULT 'application' CHECK (source IN ('application','historical_import','manual')),
 source_reference text CHECK (char_length(source_reference) <= 200),
 retention_class text NOT NULL DEFAULT 'recruitment' CHECK (retention_class IN ('recruitment','talent_pool','hired','legal_hold')),
 retention_exception_note text CHECK (char_length(retention_exception_note) <= 1000),
 retention_until timestamptz,
 merged_into uuid REFERENCES public.careers_candidates(id),
 anonymized_at timestamptz,
 created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now(), updated_by uuid,
 CHECK (merged_into IS NULL OR merged_into <> id)
);

-- One row per submission. Holds the details exactly as submitted; the candidate record is separate.
CREATE TABLE public.careers_applications (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 reference text NOT NULL UNIQUE,
 job_id uuid NOT NULL REFERENCES public.careers_jobs(id),
 candidate_id uuid REFERENCES public.careers_candidates(id),          -- set only for a new person, or after Admin confirmation
 matched_candidate_id uuid REFERENCES public.careers_candidates(id),  -- suggestion only, never a verified identity
 match_status text NOT NULL DEFAULT 'new' CHECK (match_status IN ('new','suggested','confirmed','rejected')),
 repeat_of uuid REFERENCES public.careers_applications(id),
 status text NOT NULL DEFAULT 'new' CHECK (status IN ('new','in_review','shortlisted','interview','rejected','hired','withdrawn')),
 language text NOT NULL DEFAULT 'en' CHECK (language IN ('en','es')),
 submitted_first_name text CHECK (char_length(submitted_first_name) <= 100),
 submitted_last_name text CHECK (char_length(submitted_last_name) <= 100),
 submitted_email text CHECK (char_length(submitted_email) <= 255),
 submitted_email_normalized text,
 submitted_phone text CHECK (char_length(submitted_phone) <= 40),
 submitted_location text CHECK (char_length(submitted_location) <= 160),
 submitted_position text CHECK (char_length(submitted_position) <= 160),
 submitted_linkedin_url text CHECK (char_length(submitted_linkedin_url) <= 300),
 comments text CHECK (char_length(comments) <= 4000),
 source text NOT NULL DEFAULT 'web_form' CHECK (source IN ('web_form','historical_import','manual')),
 idempotency_key uuid UNIQUE,                                         -- duplicate-submission protection
 submitted_at timestamptz NOT NULL DEFAULT now(),
 status_changed_at timestamptz NOT NULL DEFAULT now(),
 retention_until timestamptz,
 anonymized_at timestamptz,
 updated_at timestamptz NOT NULL DEFAULT now(), updated_by uuid,
 CHECK (match_status <> 'suggested' OR (candidate_id IS NULL AND matched_candidate_id IS NOT NULL)),
 CHECK (match_status NOT IN ('new','confirmed') OR candidate_id IS NOT NULL OR anonymized_at IS NOT NULL)
);

-- CV metadata. Files start in private quarantine; the staff-readable bucket can only ever hold files that passed both checks.
CREATE TABLE public.careers_application_documents (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 application_id uuid NOT NULL REFERENCES public.careers_applications(id),
 kind text NOT NULL DEFAULT 'cv' CHECK (kind IN ('cv')),
 bucket text NOT NULL DEFAULT 'careers-cv-quarantine' CHECK (bucket IN ('careers-cv-quarantine','careers-cv')),
 storage_path text NOT NULL UNIQUE CHECK (storage_path ~ '^[0-9a-f-]{36}/[0-9a-f-]{36}$'),
 original_filename text NOT NULL CHECK (char_length(original_filename) BETWEEN 1 AND 255),
 detected_type text NOT NULL CHECK (detected_type IN ('pdf')),   -- PDF only at launch; another format needs a new, separately approved migration
 size_bytes integer NOT NULL CHECK (size_bytes BETWEEN 1 AND 10485760),
 sha256 text NOT NULL CHECK (sha256 ~ '^[0-9a-f]{64}$'),
 -- Check 1 of 2: strict PDF inspection. Recorded on its own; final once passed or rejected.
 inspection_status text NOT NULL DEFAULT 'pending' CHECK (inspection_status IN ('pending','passed','rejected')),
 inspection_engine text CHECK (char_length(inspection_engine) <= 80),
 inspected_at timestamptz,
 -- Check 2 of 2: malware scan. Recorded on its own; clean and infected are final; failed may only be queued again.
 scan_status text NOT NULL DEFAULT 'pending' CHECK (scan_status IN ('pending','clean','infected','failed')),
 scan_engine text CHECK (char_length(scan_engine) <= 80),
 scan_attempts integer NOT NULL DEFAULT 0 CHECK (scan_attempts BETWEEN 0 AND 12),   -- hard ceiling: no endless retry loop
 scan_next_attempt_at timestamptz NOT NULL DEFAULT now(), scan_locked_until timestamptz,
 scan_last_error_code text CHECK (char_length(scan_last_error_code) <= 100),
 scanned_at timestamptz, released_at timestamptz, deleted_at timestamptz,
 -- Independent encrypted backup markers (the copy itself lives outside Supabase).
 backed_up_at timestamptz, backup_verified_at timestamptz, backup_removed_at timestamptz,
 created_at timestamptz NOT NULL DEFAULT now(),
 CHECK (inspection_status = 'pending' OR (inspection_engine IS NOT NULL AND inspected_at IS NOT NULL)),   -- a result names its check
 CHECK (scan_status NOT IN ('clean','infected') OR (scan_engine IS NOT NULL AND scanned_at IS NOT NULL)),
 CHECK (released_at IS NULL OR (inspection_status = 'passed' AND scan_status = 'clean')),   -- BOTH checks, or no release
 CHECK ((bucket = 'careers-cv') = (released_at IS NOT NULL)),                               -- staff bucket if and only if released
 CHECK (backed_up_at IS NULL OR released_at IS NOT NULL)
);

-- Single-use CV download grants. Creating one is the logged authorization; using it is the logged delivery.
-- A grant can only exist for a clean, released, undeleted file (enforced by trigger, also against the service).
CREATE TABLE public.careers_download_grants (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 document_id uuid NOT NULL REFERENCES public.careers_application_documents(id),
 application_id uuid NOT NULL REFERENCES public.careers_applications(id),
 actor_user_id uuid NOT NULL,
 token_sha256 text NOT NULL UNIQUE CHECK (token_sha256 ~ '^[0-9a-f]{64}$'),
 authorized_at timestamptz NOT NULL DEFAULT now(), expires_at timestamptz NOT NULL, used_at timestamptz
);

-- Consent ledger (append-only). A withdrawal is a new row; nothing is edited or removed.
CREATE TABLE public.careers_consents (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 application_id uuid REFERENCES public.careers_applications(id),
 candidate_id uuid REFERENCES public.careers_candidates(id),
 purpose text NOT NULL CHECK (purpose IN ('recruitment','talent_pool')),
 action text NOT NULL CHECK (action IN ('granted','declined','withdrawn')),
 notice_id uuid NOT NULL REFERENCES public.careers_privacy_notices(id),
 language text NOT NULL CHECK (language IN ('en','es')),
 provenance text NOT NULL DEFAULT 'web_form' CHECK (provenance IN ('web_form','staff_recorded','historical_import')),
 recorded_at timestamptz NOT NULL DEFAULT now(), recorded_by uuid,
 CHECK (application_id IS NOT NULL OR candidate_id IS NOT NULL)
);

-- Internal recruitment notes (append-only).
CREATE TABLE public.careers_application_notes (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 application_id uuid NOT NULL REFERENCES public.careers_applications(id),
 author_user_id uuid NOT NULL,
 body text NOT NULL CHECK (char_length(btrim(body)) BETWEEN 1 AND 5000),
 created_at timestamptz NOT NULL DEFAULT now()
);

-- Activity history (append-only). Stores what happened and field names, never personal values.
CREATE TABLE public.careers_application_events (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 application_id uuid REFERENCES public.careers_applications(id),
 candidate_id uuid REFERENCES public.careers_candidates(id),
 actor_user_id uuid,
 event_type text NOT NULL CHECK (event_type ~ '^[a-z_]{1,60}$'),
 detail jsonb NOT NULL DEFAULT '{}'::jsonb,
 created_at timestamptz NOT NULL DEFAULT now()
);

-- Access, correction, deletion, objection and consent-withdrawal requests (Admin only).
CREATE TABLE public.careers_data_requests (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 candidate_id uuid REFERENCES public.careers_candidates(id),
 application_id uuid REFERENCES public.careers_applications(id),
 request_type text NOT NULL CHECK (request_type IN ('access','correction','deletion','objection','consent_withdrawal')),
 status text NOT NULL DEFAULT 'open' CHECK (status IN ('open','in_progress','completed','rejected')),
 received_at timestamptz NOT NULL DEFAULT now(), due_at timestamptz, completed_at timestamptz,
 outcome_note text CHECK (char_length(outcome_note) <= 2000),
 created_by uuid, handled_by uuid,
 created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now(),
 CHECK (candidate_id IS NOT NULL OR application_id IS NOT NULL)
);

-- Erasure ledger: re-applied after any restore so restored backups cannot bring erased people back.
CREATE TABLE public.careers_erasure_log (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 candidate_id uuid, application_id uuid,                              -- identifiers only, intentionally no foreign keys
 scope text NOT NULL CHECK (scope IN ('documents_deleted','anonymized','full')),
 reason text NOT NULL CHECK (reason IN ('retention','data_request','consent_withdrawal','manual')),
 erased_at timestamptz NOT NULL DEFAULT now(), erased_by uuid,
 CHECK (candidate_id IS NOT NULL OR application_id IS NOT NULL)
);

-- Outgoing email queue. One row per application and kind prevents duplicate emails. Holds no addresses or content.
CREATE TABLE public.careers_email_outbox (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 application_id uuid NOT NULL REFERENCES public.careers_applications(id),
 kind text NOT NULL CHECK (kind IN ('candidate_confirmation','team_notification')),
 language text NOT NULL DEFAULT 'en' CHECK (language IN ('en','es')),
 status text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending','sending','sent','delivered','bounced','failed','dead')),
 attempts integer NOT NULL DEFAULT 0 CHECK (attempts BETWEEN 0 AND 12),             -- hard ceiling: no endless retry loop
 next_attempt_at timestamptz NOT NULL DEFAULT now(), locked_until timestamptz,
 provider_message_id text CHECK (char_length(provider_message_id) <= 200),
 last_error_code text CHECK (char_length(last_error_code) <= 100),
 created_at timestamptz NOT NULL DEFAULT now(), sent_at timestamptz, delivered_at timestamptz, updated_at timestamptz NOT NULL DEFAULT now(),
 UNIQUE (application_id, kind)
);

-- Request-limit counters. Keys are keyed hashes only: no raw network address or email is ever stored.
CREATE TABLE public.careers_apply_limits (
 bucket text NOT NULL CHECK (bucket ~ '^[a-z_]{1,32}:[0-9a-f]{64}$'),
 window_start timestamptz NOT NULL,
 hits integer NOT NULL DEFAULT 0 CHECK (hits >= 0),
 expires_at timestamptz NOT NULL,
 PRIMARY KEY (bucket, window_start)
);

-- Upload reservations, so unfinished or abandoned uploads can be found and removed.
CREATE TABLE public.careers_upload_intents (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 job_id uuid NOT NULL REFERENCES public.careers_jobs(id),
 storage_path text NOT NULL UNIQUE CHECK (storage_path ~ '^[0-9a-f-]{36}/[0-9a-f-]{36}$'),
 idempotency_key uuid NOT NULL UNIQUE,
 created_at timestamptz NOT NULL DEFAULT now(), expires_at timestamptz NOT NULL,
 consumed_at timestamptz, removed_at timestamptz
);

-- Run register for scheduled processes: at most one running instance per process, with history for monitoring.
CREATE TABLE public.careers_job_runs (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 job text NOT NULL CHECK (job IN ('email_retry','scan_retry','upload_cleanup','limits_purge','retention_check','cv_backup','backup_verify')),
 status text NOT NULL DEFAULT 'running' CHECK (status IN ('running','succeeded','failed','abandoned')),
 started_at timestamptz NOT NULL DEFAULT now(), lock_expires_at timestamptz NOT NULL, finished_at timestamptz,
 processed integer NOT NULL DEFAULT 0 CHECK (processed >= 0), failed integer NOT NULL DEFAULT 0 CHECK (failed >= 0),
 error_code text CHECK (char_length(error_code) <= 100),
 CHECK ((status = 'running') = (finished_at IS NULL))
);
CREATE UNIQUE INDEX careers_job_runs_one_running_idx ON public.careers_job_runs (job) WHERE finished_at IS NULL;

-- 4. Privileges: nothing for anonymous visitors; staff get only what the matrix allows; the backend (service_role) gets
-- explicit per-table rights only. Nobody receives TRUNCATE, REFERENCES or TRIGGER.
DO $$ DECLARE t text; BEGIN
 FOREACH t IN ARRAY ARRAY['careers_privacy_notices','careers_retention_settings','careers_candidates','careers_applications',
  'careers_application_documents','careers_consents','careers_application_notes','careers_application_events','careers_data_requests',
  'careers_erasure_log','careers_email_outbox','careers_apply_limits','careers_upload_intents','careers_download_grants','careers_job_runs'] LOOP
  EXECUTE format('REVOKE ALL ON public.%I FROM PUBLIC, anon, authenticated, service_role', t);
  EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY', t);
  EXECUTE format('ALTER TABLE public.%I FORCE ROW LEVEL SECURITY', t);
 END LOOP;
END $$;

-- Backend (service_role): read-only where staff or the activity writer own the writes.
GRANT SELECT ON public.careers_privacy_notices, public.careers_retention_settings, public.careers_data_requests TO service_role;
GRANT SELECT ON public.careers_application_events TO service_role;            -- history is written only by the restricted activity writer
GRANT SELECT, INSERT, UPDATE ON public.careers_candidates, public.careers_applications, public.careers_application_documents,
 public.careers_email_outbox TO service_role;                                 -- no DELETE: people and files are anonymized or marked, never removed here
GRANT SELECT, INSERT ON public.careers_consents, public.careers_erasure_log, public.careers_download_grants TO service_role;
GRANT SELECT ON public.careers_application_notes TO service_role;
GRANT UPDATE (body) ON public.careers_application_notes TO service_role;      -- erasure redaction only, further restricted by trigger
GRANT SELECT, INSERT, UPDATE, DELETE ON public.careers_apply_limits, public.careers_upload_intents, public.careers_job_runs TO service_role;  -- housekeeping data

GRANT SELECT, INSERT ON public.careers_privacy_notices TO authenticated;
GRANT SELECT ON public.careers_retention_settings TO authenticated;
GRANT UPDATE (recruitment_months, talent_pool_months) ON public.careers_retention_settings TO authenticated;
GRANT SELECT ON public.careers_candidates TO authenticated;
GRANT UPDATE (first_name, last_name, email, phone, current_location, current_position, linkedin_url, preferred_language,
              identity_verified, talent_pool, retention_class, retention_exception_note, retention_until, merged_into)
 ON public.careers_candidates TO authenticated;
GRANT SELECT ON public.careers_applications TO authenticated;
GRANT UPDATE (status, candidate_id, match_status) ON public.careers_applications TO authenticated;
-- Staff never see where a file is stored or its hash; files are reachable only through the logging download function.
GRANT SELECT (id, application_id, kind, original_filename, detected_type, size_bytes, inspection_status, inspected_at, scan_status, scanned_at, released_at, deleted_at, created_at)
 ON public.careers_application_documents TO authenticated;
GRANT SELECT, INSERT ON public.careers_consents TO authenticated;
GRANT SELECT ON public.careers_application_notes TO authenticated;
GRANT INSERT (application_id, body) ON public.careers_application_notes TO authenticated;
GRANT SELECT ON public.careers_application_events TO authenticated;
GRANT SELECT, INSERT ON public.careers_data_requests TO authenticated;
GRANT UPDATE (status, due_at, outcome_note) ON public.careers_data_requests TO authenticated;
GRANT SELECT ON public.careers_erasure_log TO authenticated;
GRANT SELECT (id, application_id, kind, status, attempts, sent_at, delivered_at, last_error_code, created_at) ON public.careers_email_outbox TO authenticated;
GRANT SELECT (id, document_id, application_id, actor_user_id, authorized_at, used_at) ON public.careers_download_grants TO authenticated;
GRANT UPDATE (used_at) ON public.careers_download_grants TO authenticated;    -- using one's own grant; every condition is re-checked by trigger
GRANT SELECT ON public.careers_job_runs TO authenticated;
GRANT INSERT ON public.careers_application_events TO sync_careers_app_audit_writer;
-- careers_apply_limits and careers_upload_intents: no staff or visitor access at all.

-- 5. Row policies (Admin/Editor resolved by the existing careers_role()).
CREATE POLICY careers_notices_read ON public.careers_privacy_notices FOR SELECT TO authenticated USING (public.careers_role() IN ('admin','editor'));
CREATE POLICY careers_notices_add ON public.careers_privacy_notices FOR INSERT TO authenticated WITH CHECK (public.careers_role() = 'admin');
CREATE POLICY careers_retention_read ON public.careers_retention_settings FOR SELECT TO authenticated USING (public.careers_role() IN ('admin','editor'));
CREATE POLICY careers_retention_edit ON public.careers_retention_settings FOR UPDATE TO authenticated USING (public.careers_role() = 'admin') WITH CHECK (public.careers_role() = 'admin');
CREATE POLICY careers_candidates_read ON public.careers_candidates FOR SELECT TO authenticated USING (public.careers_role() IN ('admin','editor'));
CREATE POLICY careers_candidates_edit ON public.careers_candidates FOR UPDATE TO authenticated USING (public.careers_role() = 'admin') WITH CHECK (public.careers_role() = 'admin');
CREATE POLICY careers_applications_read ON public.careers_applications FOR SELECT TO authenticated USING (public.careers_role() IN ('admin','editor'));
CREATE POLICY careers_applications_edit ON public.careers_applications FOR UPDATE TO authenticated USING (public.careers_role() IN ('admin','editor')) WITH CHECK (public.careers_role() IN ('admin','editor'));
CREATE POLICY careers_documents_read ON public.careers_application_documents FOR SELECT TO authenticated USING (public.careers_role() IN ('admin','editor'));
CREATE POLICY careers_consents_read ON public.careers_consents FOR SELECT TO authenticated USING (public.careers_role() IN ('admin','editor'));
CREATE POLICY careers_consents_withdraw ON public.careers_consents FOR INSERT TO authenticated WITH CHECK (public.careers_role() = 'admin' AND action = 'withdrawn' AND provenance = 'staff_recorded');
CREATE POLICY careers_notes_read ON public.careers_application_notes FOR SELECT TO authenticated USING (public.careers_role() IN ('admin','editor'));
CREATE POLICY careers_notes_add ON public.careers_application_notes FOR INSERT TO authenticated WITH CHECK (public.careers_role() IN ('admin','editor'));
CREATE POLICY careers_app_events_read ON public.careers_application_events FOR SELECT TO authenticated USING (public.careers_role() IN ('admin','editor'));
CREATE POLICY careers_app_events_append ON public.careers_application_events FOR INSERT TO sync_careers_app_audit_writer WITH CHECK (true);
CREATE POLICY careers_requests_read ON public.careers_data_requests FOR SELECT TO authenticated USING (public.careers_role() = 'admin');
CREATE POLICY careers_requests_add ON public.careers_data_requests FOR INSERT TO authenticated WITH CHECK (public.careers_role() = 'admin');
CREATE POLICY careers_requests_edit ON public.careers_data_requests FOR UPDATE TO authenticated USING (public.careers_role() = 'admin') WITH CHECK (public.careers_role() = 'admin');
CREATE POLICY careers_erasure_read ON public.careers_erasure_log FOR SELECT TO authenticated USING (public.careers_role() = 'admin');
CREATE POLICY careers_outbox_read ON public.careers_email_outbox FOR SELECT TO authenticated USING (public.careers_role() IN ('admin','editor'));
CREATE POLICY careers_grants_read ON public.careers_download_grants FOR SELECT TO authenticated USING (public.careers_role() = 'admin');
CREATE POLICY careers_grants_read_own ON public.careers_download_grants FOR SELECT TO authenticated USING (actor_user_id = public.careers_actor() AND public.careers_role() IN ('admin','editor'));
CREATE POLICY careers_grants_use_own ON public.careers_download_grants FOR UPDATE TO authenticated
 USING (actor_user_id = public.careers_actor() AND public.careers_role() IN ('admin','editor'))
 WITH CHECK (actor_user_id = public.careers_actor() AND public.careers_role() IN ('admin','editor'));
CREATE POLICY careers_job_runs_read ON public.careers_job_runs FOR SELECT TO authenticated USING (public.careers_role() = 'admin');

-- 6. Rules enforced in the database (run as the caller; cannot be bypassed from the browser).
CREATE FUNCTION public.careers_validate_application() RETURNS trigger LANGUAGE plpgsql SET search_path = pg_catalog AS $$
DECLARE actor_role text := public.careers_role(); open_set text[] := ARRAY['new','in_review','shortlisted','interview'];
BEGIN
 IF actor_role IS NULL AND current_user <> 'service_role' THEN RAISE EXCEPTION 'Authorized Careers role required'; END IF;
 NEW.submitted_email_normalized = nullif(lower(btrim(NEW.submitted_email)), '');
 IF TG_OP = 'INSERT' THEN
  IF current_user <> 'service_role' THEN RAISE EXCEPTION 'Applications are created by the application service only'; END IF;
  NEW.id = gen_random_uuid();
  NEW.reference = 'APP-' || extract(year FROM now())::text || '-' || upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 10));
  NEW.status = 'new'; NEW.submitted_at = now(); NEW.status_changed_at = now(); NEW.anonymized_at = NULL;
  -- Only active, non-expired vacancies accept web applications, whatever the calling code believes.
  IF NEW.source = 'web_form' AND NOT EXISTS (SELECT 1 FROM public.careers_jobs AS j WHERE j.id = NEW.job_id AND j.status = 'active' AND (j.expires_at IS NULL OR j.expires_at > now())) THEN
   RAISE EXCEPTION 'This vacancy is not accepting applications';
  END IF;
 ELSE
  IF NEW.id IS DISTINCT FROM OLD.id OR NEW.reference IS DISTINCT FROM OLD.reference OR NEW.job_id IS DISTINCT FROM OLD.job_id
     OR NEW.submitted_at IS DISTINCT FROM OLD.submitted_at OR NEW.source IS DISTINCT FROM OLD.source OR NEW.idempotency_key IS DISTINCT FROM OLD.idempotency_key THEN
   RAISE EXCEPTION 'Application identity, reference, vacancy and submission date are permanent';
  END IF;
  IF current_user <> 'service_role' THEN
   IF OLD.anonymized_at IS NOT NULL THEN RAISE EXCEPTION 'Anonymized applications cannot be changed'; END IF;
   IF NEW.status IS DISTINCT FROM OLD.status AND actor_role = 'editor' AND NOT (OLD.status = ANY(open_set) AND NEW.status = ANY(open_set)) THEN
    RAISE EXCEPTION 'Only Admin may set or reopen Rejected, Hired or Withdrawn';
   END IF;
   IF NEW.candidate_id IS DISTINCT FROM OLD.candidate_id OR NEW.match_status IS DISTINCT FROM OLD.match_status THEN
    IF actor_role IS DISTINCT FROM 'admin' THEN RAISE EXCEPTION 'Only Admin may confirm or reject a candidate match'; END IF;
    IF OLD.match_status <> 'suggested' THEN RAISE EXCEPTION 'Only a suggested match can be decided'; END IF;
    IF NEW.match_status = 'confirmed' AND NEW.candidate_id IS DISTINCT FROM OLD.matched_candidate_id THEN RAISE EXCEPTION 'A confirmed match must use the suggested candidate'; END IF;
    IF NEW.match_status NOT IN ('confirmed','rejected') THEN RAISE EXCEPTION 'A match is either confirmed or rejected'; END IF;
    -- A rejected match keeps candidate_id empty here; the application service then creates a separate candidate.
    IF NEW.match_status = 'rejected' AND NEW.candidate_id IS NOT NULL THEN RAISE EXCEPTION 'A rejected match cannot be linked by staff'; END IF;
   END IF;
  END IF;
  IF NEW.status IS DISTINCT FROM OLD.status THEN NEW.status_changed_at = now(); END IF;
 END IF;
 NEW.updated_at = now(); NEW.updated_by = public.careers_actor(); RETURN NEW;
END $$;

CREATE FUNCTION public.careers_validate_candidate() RETURNS trigger LANGUAGE plpgsql SET search_path = pg_catalog AS $$
DECLARE actor_role text := public.careers_role();
BEGIN
 IF TG_OP = 'INSERT' THEN
  IF current_user <> 'service_role' THEN RAISE EXCEPTION 'Candidates are created by the application service only'; END IF;
  NEW.id = gen_random_uuid(); NEW.created_at = now(); NEW.identity_verified = false; NEW.anonymized_at = NULL; NEW.merged_into = NULL;
 ELSE
  IF current_user <> 'service_role' AND actor_role IS DISTINCT FROM 'admin' THEN RAISE EXCEPTION 'Only Admin may change candidate information'; END IF;
  IF NEW.id IS DISTINCT FROM OLD.id OR NEW.created_at IS DISTINCT FROM OLD.created_at OR NEW.source IS DISTINCT FROM OLD.source OR NEW.source_reference IS DISTINCT FROM OLD.source_reference THEN
   RAISE EXCEPTION 'Candidate identity and origin are permanent';
  END IF;
  IF current_user <> 'service_role' AND OLD.anonymized_at IS NOT NULL THEN RAISE EXCEPTION 'Anonymized candidates cannot be changed'; END IF;
 END IF;
 NEW.email_normalized = nullif(lower(btrim(NEW.email)), '');
 NEW.phone_normalized = nullif(regexp_replace(coalesce(NEW.phone, ''), '[^0-9]', '', 'g'), '');
 NEW.updated_at = now(); NEW.updated_by = public.careers_actor(); RETURN NEW;
END $$;

-- Stamps author/time on staff-written rows so the browser cannot choose them.
CREATE FUNCTION public.careers_stamp_staff_row() RETURNS trigger LANGUAGE plpgsql SET search_path = pg_catalog AS $$
BEGIN
 IF TG_TABLE_NAME = 'careers_application_notes' THEN
  IF current_user <> 'service_role' THEN NEW.id = gen_random_uuid(); NEW.author_user_id = public.careers_actor(); NEW.created_at = now(); END IF;
 ELSIF TG_TABLE_NAME = 'careers_consents' THEN
  IF current_user <> 'service_role' THEN NEW.id = gen_random_uuid(); NEW.recorded_by = public.careers_actor(); END IF;
  NEW.recorded_at = now();
 ELSIF TG_TABLE_NAME = 'careers_privacy_notices' THEN
  NEW.created_at = now(); NEW.created_by = public.careers_actor();
 ELSIF TG_TABLE_NAME = 'careers_retention_settings' THEN
  NEW.updated_at = now(); NEW.updated_by = public.careers_actor();
 ELSIF TG_TABLE_NAME = 'careers_data_requests' THEN
  IF TG_OP = 'INSERT' THEN NEW.id = gen_random_uuid(); NEW.created_at = now(); NEW.created_by = public.careers_actor(); NEW.status = 'open'; NEW.completed_at = NULL;
  ELSE
   IF NEW.id IS DISTINCT FROM OLD.id OR NEW.request_type IS DISTINCT FROM OLD.request_type OR NEW.received_at IS DISTINCT FROM OLD.received_at THEN RAISE EXCEPTION 'Request identity and type are permanent'; END IF;
   NEW.handled_by = public.careers_actor();
   IF NEW.status IN ('completed','rejected') AND OLD.status NOT IN ('completed','rejected') THEN NEW.completed_at = now(); END IF;
  END IF;
  NEW.updated_at = now();
 END IF;
 RETURN NEW;
END $$;

-- Append-only guard: these rows cannot be edited, removed or truncated by anyone, staff or backend.
CREATE FUNCTION public.careers_block_change() RETURNS trigger LANGUAGE plpgsql SET search_path = pg_catalog AS $$
BEGIN RAISE EXCEPTION '% is append-only', TG_TABLE_NAME; END $$;

-- Notes are append-only too. Single exception, for erasure only: the backend may replace a note's text with the fixed
-- marker '[redacted]', and only when the application is already anonymized and an erasure ledger entry exists for it or
-- its candidate. The row, its author and its date remain; the activity writer records the redaction without the old text.
CREATE FUNCTION public.careers_guard_note() RETURNS trigger LANGUAGE plpgsql SET search_path = pg_catalog AS $$
BEGIN
 IF TG_OP = 'UPDATE' THEN
  IF current_user = 'service_role' AND NEW.id = OLD.id AND NEW.application_id = OLD.application_id
     AND NEW.author_user_id = OLD.author_user_id AND NEW.created_at = OLD.created_at
     AND NEW.body = '[redacted]' AND OLD.body <> '[redacted]'
     AND EXISTS (SELECT 1 FROM public.careers_applications AS a WHERE a.id = OLD.application_id AND a.anonymized_at IS NOT NULL
                 AND EXISTS (SELECT 1 FROM public.careers_erasure_log AS e WHERE e.scope IN ('anonymized','full')
                             AND (e.application_id = a.id OR (a.candidate_id IS NOT NULL AND e.candidate_id = a.candidate_id)))) THEN
   RETURN NEW;
  END IF;
 END IF;
 RAISE EXCEPTION 'careers_application_notes is append-only';
END $$;

-- Document rules that hold for everyone, including the backend: a new document starts in quarantine with both checks
-- pending; a file's identity is permanent; each check result is final and server-dated; attempts only grow; a release
-- needs both checks, is permanent, and a file never moves back from the staff bucket to quarantine.
CREATE FUNCTION public.careers_guard_document() RETURNS trigger LANGUAGE plpgsql SET search_path = pg_catalog AS $$
BEGIN
 IF TG_OP = 'INSERT' THEN
  IF NEW.bucket <> 'careers-cv-quarantine' OR NEW.inspection_status <> 'pending' OR NEW.scan_status <> 'pending'
     OR NEW.inspection_engine IS NOT NULL OR NEW.inspected_at IS NOT NULL OR NEW.scan_engine IS NOT NULL OR NEW.scanned_at IS NOT NULL
     OR NEW.released_at IS NOT NULL OR NEW.deleted_at IS NOT NULL OR NEW.scan_attempts <> 0
     OR NEW.backed_up_at IS NOT NULL OR NEW.backup_verified_at IS NOT NULL OR NEW.backup_removed_at IS NOT NULL THEN
   RAISE EXCEPTION 'A new document starts in quarantine with both checks pending';
  END IF;
  NEW.id = gen_random_uuid(); NEW.created_at = now(); RETURN NEW;
 END IF;
 IF NEW.id IS DISTINCT FROM OLD.id OR NEW.application_id IS DISTINCT FROM OLD.application_id OR NEW.storage_path IS DISTINCT FROM OLD.storage_path
    OR NEW.sha256 IS DISTINCT FROM OLD.sha256 OR NEW.size_bytes IS DISTINCT FROM OLD.size_bytes OR NEW.detected_type IS DISTINCT FROM OLD.detected_type
    OR NEW.kind IS DISTINCT FROM OLD.kind OR NEW.created_at IS DISTINCT FROM OLD.created_at THEN
  RAISE EXCEPTION 'Document identity is permanent';
 END IF;
 -- Check 1: inspection. pending -> passed | rejected, then frozen.
 IF OLD.inspection_status <> 'pending' AND (NEW.inspection_status IS DISTINCT FROM OLD.inspection_status
    OR NEW.inspection_engine IS DISTINCT FROM OLD.inspection_engine OR NEW.inspected_at IS DISTINCT FROM OLD.inspected_at) THEN
  RAISE EXCEPTION 'An inspection result is final';
 END IF;
 IF OLD.inspection_status = 'pending' AND NEW.inspection_status <> 'pending' THEN NEW.inspected_at = now(); END IF;
 -- Check 2: malware scan. pending -> clean | infected | failed; failed -> pending only; clean and infected frozen.
 IF NEW.scan_status IS DISTINCT FROM OLD.scan_status AND NOT (
      (OLD.scan_status = 'pending' AND NEW.scan_status IN ('clean','infected','failed'))
   OR (OLD.scan_status = 'failed' AND NEW.scan_status = 'pending')) THEN   -- a failed scan may only be queued again, never released
  RAISE EXCEPTION 'A scan verdict is final';
 END IF;
 IF OLD.scan_status IN ('clean','infected') AND (NEW.scan_engine IS DISTINCT FROM OLD.scan_engine OR NEW.scanned_at IS DISTINCT FROM OLD.scanned_at) THEN
  RAISE EXCEPTION 'A scan verdict is final';
 END IF;
 IF NEW.scan_status IN ('clean','infected') AND OLD.scan_status = 'pending' THEN NEW.scanned_at = now(); END IF;
 IF NEW.scan_attempts < OLD.scan_attempts THEN RAISE EXCEPTION 'Scan attempts cannot be reset'; END IF;
 -- Release.
 IF OLD.bucket = 'careers-cv' AND NEW.bucket <> 'careers-cv' THEN RAISE EXCEPTION 'A released document cannot return to quarantine'; END IF;
 IF OLD.released_at IS NOT NULL AND NEW.released_at IS DISTINCT FROM OLD.released_at THEN RAISE EXCEPTION 'A release cannot be altered'; END IF;
 IF OLD.released_at IS NULL AND NEW.released_at IS NOT NULL THEN
  IF NEW.deleted_at IS NOT NULL THEN RAISE EXCEPTION 'A deleted document cannot be released'; END IF;
  NEW.released_at = now();
 END IF;
 IF OLD.deleted_at IS NOT NULL AND NEW.deleted_at IS DISTINCT FROM OLD.deleted_at THEN RAISE EXCEPTION 'A deleted document stays deleted'; END IF;
 RETURN NEW;
END $$;

-- Download grants. Issued by the backend only for a document that passed both checks, is released and not deleted, to an
-- active staff member, for at most 5 minutes. Used exactly once, and every condition is checked again at the moment of
-- use: the caller must be the same signed-in staff member, still active; the document must still be available.
-- Two simultaneous uses cannot both succeed: the second waits for the row, then sees it already used.
CREATE FUNCTION public.careers_guard_download_grant() RETURNS trigger LANGUAGE plpgsql SET search_path = pg_catalog AS $$
BEGIN
 IF TG_OP = 'INSERT' THEN
  NEW.id = gen_random_uuid(); NEW.authorized_at = now(); NEW.used_at = NULL;
  IF NEW.expires_at IS NULL OR NEW.expires_at <= now() OR NEW.expires_at > now() + interval '5 minutes' THEN RAISE EXCEPTION 'Invalid download grant lifetime'; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.careers_application_documents AS d WHERE d.id = NEW.document_id AND d.application_id = NEW.application_id
                 AND d.inspection_status = 'passed' AND d.scan_status = 'clean' AND d.released_at IS NOT NULL AND d.deleted_at IS NULL) THEN
   RAISE EXCEPTION 'Only a clean, released document can be downloaded';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.careers_admin_users AS u WHERE u.user_id = NEW.actor_user_id AND u.active AND u.role IN ('admin','editor')) THEN
   RAISE EXCEPTION 'Download grants are issued to active Careers staff only';
  END IF;
  RETURN NEW;
 END IF;
 IF NEW.id IS DISTINCT FROM OLD.id OR NEW.document_id IS DISTINCT FROM OLD.document_id OR NEW.application_id IS DISTINCT FROM OLD.application_id
    OR NEW.actor_user_id IS DISTINCT FROM OLD.actor_user_id OR NEW.token_sha256 IS DISTINCT FROM OLD.token_sha256
    OR NEW.authorized_at IS DISTINCT FROM OLD.authorized_at OR NEW.expires_at IS DISTINCT FROM OLD.expires_at THEN
  RAISE EXCEPTION 'A download grant cannot be altered';
 END IF;
 IF OLD.used_at IS NOT NULL THEN RAISE EXCEPTION 'A download grant can be used once'; END IF;
 IF OLD.expires_at <= clock_timestamp() THEN RAISE EXCEPTION 'This download grant has expired'; END IF;
 IF public.careers_actor() IS DISTINCT FROM OLD.actor_user_id THEN RAISE EXCEPTION 'A download grant can be used only by the staff member it was issued to'; END IF;
 IF coalesce(public.careers_role(), '') NOT IN ('admin','editor') THEN RAISE EXCEPTION 'Download grants are usable by active Careers staff only'; END IF;
 IF NOT EXISTS (SELECT 1 FROM public.careers_application_documents AS d WHERE d.id = OLD.document_id AND d.application_id = OLD.application_id
                AND d.inspection_status = 'passed' AND d.scan_status = 'clean' AND d.released_at IS NOT NULL AND d.deleted_at IS NULL) THEN
  RAISE EXCEPTION 'Only a clean, released document can be downloaded';
 END IF;
 NEW.used_at = now(); RETURN NEW;
END $$;

-- Scheduled-process lock. Returns a run id, or NULL when another instance of the same process is still running.
-- A run that outlives its lock is marked abandoned, so a crash can never block the process for good.
CREATE FUNCTION public.careers_job_start(p_job text, p_max_runtime interval) RETURNS uuid LANGUAGE plpgsql SET search_path = pg_catalog AS $$
DECLARE run uuid;
BEGIN
 IF p_max_runtime < interval '10 seconds' OR p_max_runtime > interval '1 hour' THEN RAISE EXCEPTION 'Invalid maximum runtime'; END IF;
 UPDATE public.careers_job_runs SET status = 'abandoned', finished_at = now(), error_code = 'lock_expired' WHERE job = p_job AND finished_at IS NULL AND lock_expires_at < now();
 DELETE FROM public.careers_job_runs WHERE finished_at < now() - interval '90 days';
 INSERT INTO public.careers_job_runs (job, lock_expires_at) VALUES (p_job, now() + p_max_runtime)
  ON CONFLICT (job) WHERE finished_at IS NULL DO NOTHING RETURNING id INTO run;
 RETURN run;
END $$;

CREATE FUNCTION public.careers_job_finish(p_run uuid, p_succeeded boolean, p_processed integer, p_failed integer, p_error_code text) RETURNS boolean LANGUAGE plpgsql SET search_path = pg_catalog AS $$
DECLARE n integer;
BEGIN
 UPDATE public.careers_job_runs SET status = CASE WHEN p_succeeded THEN 'succeeded' ELSE 'failed' END, finished_at = now(),
  processed = greatest(coalesce(p_processed, 0), 0), failed = greatest(coalesce(p_failed, 0), 0), error_code = left(p_error_code, 100)
  WHERE id = p_run AND finished_at IS NULL;
 GET DIAGNOSTICS n = ROW_COUNT; RETURN n = 1;
END $$;

-- Activity writer: records what happened (never personal values). Runs as the restricted owner.
-- Every significant change in one operation becomes its own event; nothing is dropped when several change together.
CREATE FUNCTION public.careers_app_audit() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE actor uuid := coalesce(nullif(pg_catalog.current_setting('request.jwt.claim.sub', true), ''), (nullif(pg_catalog.current_setting('request.jwt.claims', true), '')::jsonb ->> 'sub'))::uuid;
 app uuid; cand uuid; evs text[] := ARRAY[]::text[]; dets jsonb[] := ARRAY[]::jsonb[]; changed text[]; i integer;
BEGIN
 IF TG_TABLE_NAME = 'careers_applications' THEN
  app = NEW.id; cand = NEW.candidate_id;
  IF TG_OP = 'INSERT' THEN
   evs = array_append(evs, 'submitted'); dets = array_append(dets, jsonb_build_object('source', NEW.source, 'match_status', NEW.match_status));
  ELSE
   IF NEW.status IS DISTINCT FROM OLD.status THEN
    evs = array_append(evs, 'status_changed'); dets = array_append(dets, jsonb_build_object('from', OLD.status, 'to', NEW.status)); END IF;
   IF NEW.match_status IS DISTINCT FROM OLD.match_status THEN
    evs = array_append(evs, 'match_' || NEW.match_status); dets = array_append(dets, '{}'::jsonb); END IF;
   IF NEW.anonymized_at IS NOT NULL AND OLD.anonymized_at IS NULL THEN
    evs = array_append(evs, 'anonymized'); dets = array_append(dets, '{}'::jsonb); END IF;
  END IF;
 ELSIF TG_TABLE_NAME = 'careers_application_notes' THEN
  app = NEW.application_id;
  IF TG_OP = 'INSERT' THEN
   evs = array_append(evs, 'note_added'); dets = array_append(dets, jsonb_build_object('note_id', NEW.id));
  ELSIF NEW.body IS DISTINCT FROM OLD.body THEN   -- only an erasure redaction can reach here; the old text is not recorded
   evs = array_append(evs, 'note_redacted'); dets = array_append(dets, jsonb_build_object('note_id', NEW.id));
  END IF;
 ELSIF TG_TABLE_NAME = 'careers_consents' THEN
  app = NEW.application_id; cand = NEW.candidate_id;
  evs = array_append(evs, 'consent_' || NEW.action); dets = array_append(dets, jsonb_build_object('purpose', NEW.purpose, 'notice_id', NEW.notice_id));
 ELSIF TG_TABLE_NAME = 'careers_application_documents' THEN
  app = NEW.application_id;
  IF TG_OP = 'INSERT' THEN
   evs = array_append(evs, 'document_received'); dets = array_append(dets, jsonb_build_object('document_id', NEW.id));
  ELSE
   IF NEW.inspection_status IS DISTINCT FROM OLD.inspection_status THEN
    evs = array_append(evs, 'document_inspection_' || NEW.inspection_status); dets = array_append(dets, jsonb_build_object('document_id', NEW.id, 'engine', NEW.inspection_engine)); END IF;
   IF NEW.scan_status IS DISTINCT FROM OLD.scan_status THEN
    evs = array_append(evs, 'document_scan_' || NEW.scan_status); dets = array_append(dets, jsonb_build_object('document_id', NEW.id, 'engine', NEW.scan_engine)); END IF;
   IF NEW.released_at IS NOT NULL AND OLD.released_at IS NULL THEN
    evs = array_append(evs, 'document_released'); dets = array_append(dets, jsonb_build_object('document_id', NEW.id)); END IF;
   IF NEW.deleted_at IS NOT NULL AND OLD.deleted_at IS NULL THEN
    evs = array_append(evs, 'document_deleted'); dets = array_append(dets, jsonb_build_object('document_id', NEW.id)); END IF;
  END IF;
 ELSIF TG_TABLE_NAME = 'careers_download_grants' THEN
  -- The verified staff id on the grant is the actor, for both the authorization and the use.
  app = NEW.application_id; actor = NEW.actor_user_id;
  IF TG_OP = 'INSERT' THEN
   evs = array_append(evs, 'cv_download_authorized'); dets = array_append(dets, jsonb_build_object('document_id', NEW.document_id, 'grant_id', NEW.id));
  ELSIF NEW.used_at IS NOT NULL AND OLD.used_at IS NULL THEN
   evs = array_append(evs, 'cv_download_started'); dets = array_append(dets, jsonb_build_object('document_id', NEW.document_id, 'grant_id', NEW.id));
  END IF;
 ELSIF TG_TABLE_NAME = 'careers_candidates' THEN
  cand = NEW.id;
  IF TG_OP = 'INSERT' THEN
   evs = array_append(evs, 'candidate_created'); dets = array_append(dets, jsonb_build_object('source', NEW.source));
  ELSE
   IF NEW.anonymized_at IS NOT NULL AND OLD.anonymized_at IS NULL THEN
    evs = array_append(evs, 'candidate_anonymized'); dets = array_append(dets, '{}'::jsonb); END IF;
   IF NEW.merged_into IS DISTINCT FROM OLD.merged_into THEN
    evs = array_append(evs, 'candidate_merged'); dets = array_append(dets, jsonb_build_object('merged_into', NEW.merged_into)); END IF;
   -- Field names only, never values.
   SELECT array_agg(n.key ORDER BY n.key) INTO changed FROM jsonb_each(to_jsonb(NEW)) AS n JOIN jsonb_each(to_jsonb(OLD)) AS o ON o.key = n.key
    WHERE n.value IS DISTINCT FROM o.value AND n.key NOT IN ('updated_at','updated_by','email_normalized','phone_normalized','anonymized_at','merged_into');
   IF changed IS NOT NULL THEN
    evs = array_append(evs, 'candidate_updated'); dets = array_append(dets, jsonb_build_object('fields', to_jsonb(changed))); END IF;
  END IF;
 ELSIF TG_TABLE_NAME = 'careers_data_requests' THEN
  app = NEW.application_id; cand = NEW.candidate_id;
  evs = array_append(evs, CASE WHEN TG_OP = 'INSERT' THEN 'data_request_opened' ELSE 'data_request_' || NEW.status END);
  dets = array_append(dets, jsonb_build_object('request_id', NEW.id, 'type', NEW.request_type));
 END IF;
 FOR i IN 1 .. coalesce(array_length(evs, 1), 0) LOOP
  INSERT INTO public.careers_application_events (application_id, candidate_id, actor_user_id, event_type, detail) VALUES (app, cand, actor, evs[i], dets[i]);
 END LOOP;
 RETURN NEW;
END $$;
ALTER FUNCTION public.careers_app_audit() OWNER TO sync_careers_app_audit_writer;

-- Concurrency-safe request counter: one atomic statement per hit; returns false once the limit is exceeded.
CREATE FUNCTION public.careers_apply_limit_hit(p_bucket text, p_window interval, p_max integer) RETURNS boolean LANGUAGE plpgsql SET search_path = pg_catalog AS $$
DECLARE n integer; w timestamptz;
BEGIN
 IF p_window < interval '1 minute' OR p_window > interval '31 days' OR p_max < 1 THEN RAISE EXCEPTION 'Invalid limit window'; END IF;
 w = date_bin(p_window, now(), timestamptz '2000-01-01 00:00:00+00');
 INSERT INTO public.careers_apply_limits AS l (bucket, window_start, hits, expires_at) VALUES (p_bucket, w, 1, w + p_window * 2)
  ON CONFLICT (bucket, window_start) DO UPDATE SET hits = l.hits + 1 RETURNING l.hits INTO n;
 RETURN n <= p_max;
END $$;

-- Removes expired counters. Scheduled once a day in a later migration; safe to call at any time.
CREATE FUNCTION public.careers_apply_limits_purge() RETURNS integer LANGUAGE plpgsql SET search_path = pg_catalog AS $$
DECLARE n integer; BEGIN DELETE FROM public.careers_apply_limits WHERE expires_at < now(); GET DIAGNOSTICS n = ROW_COUNT; RETURN n; END $$;

REVOKE ALL ON FUNCTION public.careers_validate_application(), public.careers_validate_candidate(), public.careers_stamp_staff_row(),
 public.careers_block_change(), public.careers_guard_note(), public.careers_guard_document(), public.careers_guard_download_grant(),
 public.careers_app_audit(), public.careers_apply_limit_hit(text, interval, integer), public.careers_apply_limits_purge(),
 public.careers_job_start(text, interval), public.careers_job_finish(uuid, boolean, integer, integer, text)
 FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.careers_apply_limit_hit(text, interval, integer), public.careers_apply_limits_purge(),
 public.careers_job_start(text, interval), public.careers_job_finish(uuid, boolean, integer, integer, text) TO service_role;

-- 7. Triggers.
CREATE TRIGGER careers_validate_application BEFORE INSERT OR UPDATE ON public.careers_applications FOR EACH ROW EXECUTE FUNCTION public.careers_validate_application();
CREATE TRIGGER careers_validate_candidate BEFORE INSERT OR UPDATE ON public.careers_candidates FOR EACH ROW EXECUTE FUNCTION public.careers_validate_candidate();
CREATE TRIGGER careers_stamp_note BEFORE INSERT ON public.careers_application_notes FOR EACH ROW EXECUTE FUNCTION public.careers_stamp_staff_row();
CREATE TRIGGER careers_stamp_consent BEFORE INSERT ON public.careers_consents FOR EACH ROW EXECUTE FUNCTION public.careers_stamp_staff_row();
CREATE TRIGGER careers_stamp_notice BEFORE INSERT ON public.careers_privacy_notices FOR EACH ROW EXECUTE FUNCTION public.careers_stamp_staff_row();
CREATE TRIGGER careers_stamp_retention BEFORE UPDATE ON public.careers_retention_settings FOR EACH ROW EXECUTE FUNCTION public.careers_stamp_staff_row();
CREATE TRIGGER careers_stamp_request BEFORE INSERT OR UPDATE ON public.careers_data_requests FOR EACH ROW EXECUTE FUNCTION public.careers_stamp_staff_row();
CREATE TRIGGER careers_notes_append_only BEFORE UPDATE OR DELETE ON public.careers_application_notes FOR EACH ROW EXECUTE FUNCTION public.careers_guard_note();
CREATE TRIGGER careers_app_events_append_only BEFORE UPDATE OR DELETE ON public.careers_application_events FOR EACH ROW EXECUTE FUNCTION public.careers_block_change();
CREATE TRIGGER careers_consents_append_only BEFORE UPDATE OR DELETE ON public.careers_consents FOR EACH ROW EXECUTE FUNCTION public.careers_block_change();
CREATE TRIGGER careers_notices_append_only BEFORE UPDATE OR DELETE ON public.careers_privacy_notices FOR EACH ROW EXECUTE FUNCTION public.careers_block_change();
CREATE TRIGGER careers_erasure_append_only BEFORE UPDATE OR DELETE ON public.careers_erasure_log FOR EACH ROW EXECUTE FUNCTION public.careers_block_change();
-- Append-only tables also refuse TRUNCATE, which row-level triggers would not see.
CREATE TRIGGER careers_notes_no_truncate BEFORE TRUNCATE ON public.careers_application_notes FOR EACH STATEMENT EXECUTE FUNCTION public.careers_block_change();
CREATE TRIGGER careers_app_events_no_truncate BEFORE TRUNCATE ON public.careers_application_events FOR EACH STATEMENT EXECUTE FUNCTION public.careers_block_change();
CREATE TRIGGER careers_consents_no_truncate BEFORE TRUNCATE ON public.careers_consents FOR EACH STATEMENT EXECUTE FUNCTION public.careers_block_change();
CREATE TRIGGER careers_notices_no_truncate BEFORE TRUNCATE ON public.careers_privacy_notices FOR EACH STATEMENT EXECUTE FUNCTION public.careers_block_change();
CREATE TRIGGER careers_erasure_no_truncate BEFORE TRUNCATE ON public.careers_erasure_log FOR EACH STATEMENT EXECUTE FUNCTION public.careers_block_change();
CREATE TRIGGER careers_retention_single_row BEFORE DELETE ON public.careers_retention_settings FOR EACH ROW EXECUTE FUNCTION public.careers_block_change();
CREATE TRIGGER careers_guard_document BEFORE INSERT OR UPDATE ON public.careers_application_documents FOR EACH ROW EXECUTE FUNCTION public.careers_guard_document();
CREATE TRIGGER careers_guard_download_grant BEFORE INSERT OR UPDATE ON public.careers_download_grants FOR EACH ROW EXECUTE FUNCTION public.careers_guard_download_grant();
CREATE TRIGGER careers_audit_download_grant AFTER INSERT OR UPDATE ON public.careers_download_grants FOR EACH ROW EXECUTE FUNCTION public.careers_app_audit();
CREATE TRIGGER careers_audit_application AFTER INSERT OR UPDATE ON public.careers_applications FOR EACH ROW EXECUTE FUNCTION public.careers_app_audit();
CREATE TRIGGER careers_audit_note AFTER INSERT OR UPDATE ON public.careers_application_notes FOR EACH ROW EXECUTE FUNCTION public.careers_app_audit();
CREATE TRIGGER careers_audit_consent AFTER INSERT ON public.careers_consents FOR EACH ROW EXECUTE FUNCTION public.careers_app_audit();
CREATE TRIGGER careers_audit_document AFTER INSERT OR UPDATE ON public.careers_application_documents FOR EACH ROW EXECUTE FUNCTION public.careers_app_audit();
CREATE TRIGGER careers_audit_candidate AFTER INSERT OR UPDATE ON public.careers_candidates FOR EACH ROW EXECUTE FUNCTION public.careers_app_audit();
CREATE TRIGGER careers_audit_request AFTER INSERT OR UPDATE ON public.careers_data_requests FOR EACH ROW EXECUTE FUNCTION public.careers_app_audit();

-- 8. Indexes.
CREATE INDEX careers_applications_job_idx ON public.careers_applications (job_id, submitted_at DESC);
CREATE INDEX careers_applications_status_idx ON public.careers_applications (status, submitted_at DESC);
CREATE INDEX careers_applications_candidate_idx ON public.careers_applications (candidate_id);
CREATE INDEX careers_applications_matched_idx ON public.careers_applications (matched_candidate_id) WHERE matched_candidate_id IS NOT NULL;
CREATE INDEX careers_applications_email_idx ON public.careers_applications (submitted_email_normalized);
CREATE INDEX careers_applications_retention_idx ON public.careers_applications (retention_until) WHERE anonymized_at IS NULL;
CREATE INDEX careers_candidates_email_idx ON public.careers_candidates (email_normalized);
CREATE INDEX careers_candidates_phone_idx ON public.careers_candidates (phone_normalized);
CREATE INDEX careers_documents_application_idx ON public.careers_application_documents (application_id);
CREATE UNIQUE INDEX careers_documents_one_cv_idx ON public.careers_application_documents (application_id) WHERE kind = 'cv' AND deleted_at IS NULL;
CREATE INDEX careers_documents_pending_idx ON public.careers_application_documents (scan_next_attempt_at) WHERE scan_status = 'pending' AND inspection_status <> 'rejected' AND deleted_at IS NULL;
CREATE INDEX careers_documents_backup_idx ON public.careers_application_documents (released_at) WHERE released_at IS NOT NULL AND backed_up_at IS NULL AND deleted_at IS NULL;
CREATE INDEX careers_grants_document_idx ON public.careers_download_grants (document_id, authorized_at DESC);
CREATE INDEX careers_job_runs_history_idx ON public.careers_job_runs (job, started_at DESC);
CREATE INDEX careers_consents_application_idx ON public.careers_consents (application_id);
CREATE INDEX careers_consents_candidate_idx ON public.careers_consents (candidate_id);
CREATE INDEX careers_notes_application_idx ON public.careers_application_notes (application_id, created_at);
CREATE INDEX careers_app_events_application_idx ON public.careers_application_events (application_id, created_at);
CREATE INDEX careers_app_events_candidate_idx ON public.careers_application_events (candidate_id, created_at);
CREATE INDEX careers_outbox_due_idx ON public.careers_email_outbox (next_attempt_at) WHERE status IN ('pending','failed');
CREATE INDEX careers_limits_expiry_idx ON public.careers_apply_limits (expires_at);
CREATE INDEX careers_intents_expiry_idx ON public.careers_upload_intents (expires_at) WHERE consumed_at IS NULL AND removed_at IS NULL;

-- 9. Remove the temporary privileges and prove the end state inside the same transaction.
REVOKE CREATE ON SCHEMA public FROM sync_careers_app_audit_writer;
REVOKE sync_careers_app_audit_writer FROM CURRENT_USER;
DO $$ DECLARE n integer; BEGIN
 SELECT count(*) INTO n FROM pg_catalog.pg_class AS c JOIN pg_catalog.pg_namespace AS s ON s.oid = c.relnamespace
  WHERE s.nspname = 'public' AND c.relkind = 'r' AND c.relrowsecurity AND c.relforcerowsecurity AND c.relname IN
  ('careers_privacy_notices','careers_retention_settings','careers_candidates','careers_applications','careers_application_documents','careers_consents',
   'careers_application_notes','careers_application_events','careers_data_requests','careers_erasure_log','careers_email_outbox','careers_apply_limits','careers_upload_intents',
   'careers_download_grants','careers_job_runs');
 IF n <> 15 THEN RAISE EXCEPTION 'Expected 15 new tables with forced row security, found %', n; END IF;
 IF EXISTS (SELECT 1 FROM information_schema.role_table_grants WHERE table_schema = 'public' AND grantee IN ('anon','PUBLIC') AND table_name IN
  ('careers_privacy_notices','careers_retention_settings','careers_candidates','careers_applications','careers_application_documents','careers_consents',
   'careers_application_notes','careers_application_events','careers_data_requests','careers_erasure_log','careers_email_outbox','careers_apply_limits','careers_upload_intents',
   'careers_download_grants','careers_job_runs')) THEN
  RAISE EXCEPTION 'Anonymous privilege found on a candidate table';
 END IF;
 IF EXISTS (SELECT 1 FROM pg_catalog.pg_auth_members AS m JOIN pg_catalog.pg_roles AS r ON r.oid = m.roleid WHERE r.rolname = 'sync_careers_app_audit_writer' AND (m.set_option OR m.inherit_option)) THEN
  RAISE EXCEPTION 'Temporary membership in the audit writer role was not removed';
 END IF;
 IF (SELECT pg_catalog.pg_get_userbyid(p.proowner) FROM pg_catalog.pg_proc AS p WHERE p.oid = 'public.careers_app_audit()'::regprocedure) <> 'sync_careers_app_audit_writer' THEN
  RAISE EXCEPTION 'Unexpected owner for the activity writer';
 END IF;
 -- Hosted default privileges would otherwise leave these open: prove nothing is callable or readable anonymously.
 IF EXISTS (SELECT 1 FROM pg_catalog.pg_proc AS p WHERE p.pronamespace = 'public'::regnamespace AND p.proname IN
   ('careers_actor','careers_validate_application','careers_validate_candidate','careers_stamp_staff_row','careers_block_change','careers_guard_note',
    'careers_guard_document','careers_guard_download_grant','careers_app_audit','careers_apply_limit_hit','careers_apply_limits_purge','careers_job_start','careers_job_finish')
   AND (pg_catalog.has_function_privilege('anon', p.oid, 'EXECUTE') OR pg_catalog.has_function_privilege('public', p.oid, 'EXECUTE'))) THEN
  RAISE EXCEPTION 'Anonymous execute privilege found on a candidate function';
 END IF;
 IF EXISTS (SELECT 1 FROM information_schema.column_privileges WHERE table_schema = 'public' AND grantee IN ('anon','PUBLIC') AND table_name IN
  ('careers_privacy_notices','careers_retention_settings','careers_candidates','careers_applications','careers_application_documents','careers_consents',
   'careers_application_notes','careers_application_events','careers_data_requests','careers_erasure_log','careers_email_outbox','careers_apply_limits','careers_upload_intents',
   'careers_download_grants','careers_job_runs')) THEN
  RAISE EXCEPTION 'Anonymous column privilege found on a candidate table';
 END IF;
 -- Backend least privilege: no TRUNCATE, REFERENCES or TRIGGER on any candidate table; no write on history, consents'
 -- existing rows, notices or the erasure ledger beyond what is granted above.
 IF EXISTS (SELECT 1 FROM pg_catalog.pg_class AS c WHERE c.relnamespace = 'public'::regnamespace AND c.relkind = 'r' AND c.relname IN
  ('careers_privacy_notices','careers_retention_settings','careers_candidates','careers_applications','careers_application_documents','careers_consents',
   'careers_application_notes','careers_application_events','careers_data_requests','careers_erasure_log','careers_email_outbox','careers_apply_limits','careers_upload_intents',
   'careers_download_grants','careers_job_runs')
   AND pg_catalog.has_table_privilege('service_role', c.oid, 'TRUNCATE,REFERENCES,TRIGGER')) THEN
  RAISE EXCEPTION 'Backend holds TRUNCATE, REFERENCES or TRIGGER on a candidate table';
 END IF;
 IF pg_catalog.has_table_privilege('service_role', 'public.careers_application_events', 'INSERT,UPDATE,DELETE')
    OR pg_catalog.has_table_privilege('service_role', 'public.careers_consents', 'UPDATE,DELETE')
    OR pg_catalog.has_table_privilege('service_role', 'public.careers_erasure_log', 'UPDATE,DELETE')
    OR pg_catalog.has_table_privilege('service_role', 'public.careers_privacy_notices', 'INSERT,UPDATE,DELETE')
    OR pg_catalog.has_table_privilege('service_role', 'public.careers_application_notes', 'INSERT,UPDATE,DELETE') THEN
  RAISE EXCEPTION 'Backend can modify an append-only table';
 END IF;
END $$;
COMMIT;
