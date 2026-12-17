-- HOSTED ROLLBACK REHEARSAL of Migration A revision 4. Never commits: there is no COMMIT in this script, the last
-- statement always raises REHEARSAL_RESULT, and a ROLLBACK follows it. Fictional data only.
BEGIN;
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '170s';
CREATE TEMP TABLE res(i serial, t text, ok boolean, note text) ON COMMIT DROP;
CREATE TEMP TABLE ids(k text PRIMARY KEY, v text) ON COMMIT DROP;
-- Fingerprint of everything that exists before Migration A (structure, owners, grants, policies, triggers, roles).
CREATE FUNCTION pg_temp.fp(tn text[], fn text[], roles boolean) RETURNS text LANGUAGE sql AS $f$
 WITH t AS (SELECT c.oid FROM pg_class c WHERE c.relnamespace='public'::regnamespace AND c.relname = ANY(tn))
 SELECT md5(string_agg(x, E'\n' ORDER BY x)) FROM (
  SELECT 'f '||p.oid::regprocedure||' '||pg_get_userbyid(p.proowner)||' '||coalesce(p.proacl::text,'')||' '||p.prosecdef||' '||coalesce(p.proconfig::text,'')||' '||md5(p.prosrc) AS x FROM pg_proc p
   WHERE p.pronamespace='public'::regnamespace AND p.proname = ANY(fn)
  UNION ALL SELECT 't '||c.relname||' '||pg_get_userbyid(c.relowner)||' '||coalesce(c.relacl::text,'')||' '||c.relrowsecurity||c.relforcerowsecurity FROM pg_class c WHERE c.oid IN (SELECT oid FROM t)
  UNION ALL SELECT 'c '||a.attrelid::regclass||' '||a.attname||' '||format_type(a.atttypid,a.atttypmod)||' '||a.attnotnull||' '||coalesce(a.attacl::text,'')||' '||coalesce(pg_get_expr(d.adbin,d.adrelid),'')
   FROM pg_attribute a LEFT JOIN pg_attrdef d ON d.adrelid=a.attrelid AND d.adnum=a.attnum WHERE a.attrelid IN (SELECT oid FROM t) AND a.attnum>0 AND NOT a.attisdropped
  UNION ALL SELECT 'p '||p.polrelid::regclass||' '||p.polname||' '||p.polcmd::text||' '||p.polroles::regrole[]::text||' '||coalesce(pg_get_expr(p.polqual,p.polrelid),'')||' '||coalesce(pg_get_expr(p.polwithcheck,p.polrelid),'') FROM pg_policy p WHERE p.polrelid IN (SELECT oid FROM t)
  UNION ALL SELECT 'g '||g.tgrelid::regclass||' '||g.tgname||' '||g.tgenabled::text||' '||pg_get_triggerdef(g.oid) FROM pg_trigger g WHERE g.tgrelid IN (SELECT oid FROM t) AND NOT g.tgisinternal
  UNION ALL SELECT 'k '||k.conrelid::regclass||' '||k.conname||' '||pg_get_constraintdef(k.oid) FROM pg_constraint k WHERE k.conrelid IN (SELECT oid FROM t)
  UNION ALL SELECT 'i '||pg_get_indexdef(i.indexrelid) FROM pg_index i WHERE i.indrelid IN (SELECT oid FROM t)
  UNION ALL SELECT 'r '||r.rolname||r.rolcanlogin||r.rolsuper||r.rolbypassrls||r.rolcreaterole||r.rolcreatedb||r.rolinherit FROM pg_roles r WHERE roles AND r.rolname IN ('sync_careers_role_reader','sync_careers_public_reader','sync_careers_audit_writer','anon','authenticated','service_role','authenticator','postgres')
  UNION ALL SELECT 'm '||m.roleid::regrole||' '||m.member::regrole||' '||m.admin_option||m.inherit_option||m.set_option FROM pg_auth_members m
   WHERE roles AND m.roleid::regrole::text IN ('sync_careers_role_reader','sync_careers_public_reader','sync_careers_audit_writer','anon','authenticated','service_role')
  UNION ALL SELECT 'd '||d.defaclrole::regrole||' '||d.defaclnamespace::regnamespace||' '||d.defaclobjtype::text||' '||d.defaclacl::text FROM pg_default_acl d WHERE roles
 ) q $f$;
CREATE FUNCTION pg_temp.fp0() RETURNS text LANGUAGE sql AS $f$ SELECT pg_temp.fp(ARRAY['careers_admin_users','careers_clients','careers_job_events','careers_jobs','careers_public_positions'],
 ARRAY['careers_public_jobs','careers_public_payload','careers_role','careers_sync_public_and_audit','careers_touch','careers_validate_job'], true) $f$;
INSERT INTO ids VALUES ('fp0', pg_temp.fp0()), ('nsacl0', (SELECT coalesce(nspacl::text,'') FROM pg_namespace WHERE nspname='public'));
-- ===== MIGRATION A REVISION 4, UNCHANGED EXCEPT THAT ITS OWN "BEGIN;" AND "COMMIT;" LINES ARE REMOVED =====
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
-- ===== TEST HARNESS (temporary objects only; identities are the four temporary Auth accounts) =====
INSERT INTO ids VALUES ('A','6e1ae108-2980-44f1-a777-bddd8918cf6f'),('E','33f944e5-6929-4574-94fe-cd1d1b7a928d'),('O','a9d050d6-a4e5-4a72-a189-c0ea300fb7fb'),('L','04b1f76f-be03-427f-8d78-8f572617e473'),
 ('H', repeat('a',64)), ('U','update public.careers_application_documents set '), ('REL', $$bucket='careers-cv', released_at=now()$$),
 ('DI','insert into public.careers_application_documents(application_id,storage_path,original_filename,detected_type,size_bytes,sha256'),
 ('EV', $$select string_agg(event_type, ',' order by event_type) from public.careers_application_events where$$), ('CL', gen_random_uuid()::text),
 ('fpre','62c6c2108d945d142d3ca750588afc94');  -- fingerprint of the existing Careers objects taken read-only before the rehearsal
CREATE FUNCTION pg_temp.nt() RETURNS text[] LANGUAGE sql AS $f$ SELECT ARRAY['careers_privacy_notices','careers_retention_settings','careers_candidates','careers_applications','careers_application_documents',
 'careers_consents','careers_application_notes','careers_application_events','careers_data_requests','careers_erasure_log','careers_email_outbox','careers_apply_limits','careers_upload_intents','careers_download_grants','careers_job_runs'] $f$;
CREATE FUNCTION pg_temp.sub(q text) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE r record; BEGIN FOR r IN SELECT k, v FROM ids LOOP q := replace(q, '{'||r.k||'}', r.v); END LOOP; RETURN q; END $f$;
-- ru: first letter = role (p owner, s service_role, a authenticated, n anon), rest = key of the signed-in identity.
CREATE FUNCTION pg_temp.run(ru text, q text, val boolean) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE v text; me text := current_user; u text := coalesce((SELECT i.v FROM ids i WHERE i.k = substr(ru,2)), '');
 role text := CASE left(ru,1) WHEN 'p' THEN me WHEN 's' THEN 'service_role' WHEN 'a' THEN 'authenticated' WHEN 'n' THEN 'anon' END;
BEGIN
 q := pg_temp.sub(q);
 BEGIN
  PERFORM set_config('request.jwt.claim.sub', u, true);
  PERFORM set_config('request.jwt.claims', CASE WHEN u='' THEN '' ELSE json_build_object('sub',u,'role',role)::text END, true);
  EXECUTE 'set local role '||quote_ident(role);
  IF val THEN EXECUTE q INTO v; ELSE EXECUTE q; END IF;
  EXECUTE 'set local role '||quote_ident(me);
  PERFORM set_config('request.jwt.claim.sub','',true); PERFORM set_config('request.jwt.claims','',true);
  RETURN coalesce(v,'');
 EXCEPTION WHEN OTHERS THEN RETURN 'ERR '||SQLSTATE||' '||SQLERRM; END;
END $f$;
CREATE FUNCTION pg_temp.c(cond boolean, note text DEFAULT '') RETURNS void LANGUAGE sql AS $f$
 INSERT INTO res(t, ok, note) VALUES (current_setting('r.t'), coalesce(cond,false), left(note,170)) $f$;
CREATE FUNCTION pg_temp.ne(note text) RETURNS void LANGUAGE sql AS $f$ INSERT INTO res(t, ok, note) VALUES (current_setting('r.t'), NULL, note) $f$;
CREATE FUNCTION pg_temp.info(note text) RETURNS void LANGUAGE sql AS $f$ INSERT INTO res(t, ok, note) VALUES ('info', NULL, note) $f$;
CREATE FUNCTION pg_temp.v(ru text, q text) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE r text := pg_temp.run(ru, q, true); BEGIN IF r LIKE 'ERR %' THEN RAISE EXCEPTION 'step failed: % [%]', left(r,110), left(q,50); END IF; RETURN r; END $f$;
CREATE FUNCTION pg_temp.x(ru text, q text) RETURNS void LANGUAGE plpgsql AS $f$
DECLARE r text := pg_temp.run(ru, q, false); BEGIN IF r LIKE 'ERR %' THEN RAISE EXCEPTION 'step failed: % [%]', left(r,110), left(q,50); END IF; END $f$;
CREATE FUNCTION pg_temp.sv(k text, ru text, q text) RETURNS void LANGUAGE sql AS $f$
 INSERT INTO ids VALUES (k, pg_temp.v(ru, q)) ON CONFLICT (k) DO UPDATE SET v = excluded.v $f$;
CREATE FUNCTION pg_temp.eq(ru text, q text, want text) RETURNS void LANGUAGE plpgsql AS $f$
DECLARE r text := pg_temp.run(ru, q, true); BEGIN PERFORM pg_temp.c(r = pg_temp.sub(want), 'want '||left(want,30)||' got '||left(r,70)||' :: '||left(q,50)); END $f$;
CREATE FUNCTION pg_temp.rx(ru text, q text, re text) RETURNS void LANGUAGE plpgsql AS $f$
DECLARE r text := pg_temp.run(ru, q, true); BEGIN PERFORM pg_temp.c(r ~ re, 'pattern '||re||' got '||left(r,70)); END $f$;
CREATE FUNCTION pg_temp.f(ru text, q text, has text) RETURNS void LANGUAGE plpgsql AS $f$
DECLARE r text := pg_temp.run(ru, q, false); BEGIN PERFORM pg_temp.c(r LIKE 'ERR %' AND position(has IN r) > 0, 'expected refusal "'||has||'" got '||left(r,70)||' :: '||ru||' '||left(q,50)); END $f$;
CREATE FUNCTION pg_temp.test(label text, body text) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN PERFORM set_config('r.t', label, true);
 BEGIN EXECUTE 'DO $do$ BEGIN '||body||' END $do$';
 EXCEPTION WHEN OTHERS THEN INSERT INTO res(t, ok, note) VALUES (label, false, left('ERROR '||SQLSTATE||' '||SQLERRM, 220)); END;
END $f$;
-- fixtures (all fictional)
CREATE FUNCTION pg_temp.cand(k text, email text DEFAULT 'ana.fictional@example.invalid') RETURNS void LANGUAGE sql AS $f$
 SELECT pg_temp.sv(k, 's', format($q$insert into public.careers_candidates(first_name,last_name,email,phone) values('Ana','Ficticia',%L,'+52 (55) 0000-0000') returning id$q$, email)) $f$;
CREATE FUNCTION pg_temp.app(k text, job text DEFAULT 'jo', email text DEFAULT 'Ana.Fictional@Example.invalid ', xc text DEFAULT '', xv text DEFAULT '') RETURNS void LANGUAGE plpgsql AS $f$
BEGIN PERFORM pg_temp.cand(k||'_c');
 PERFORM pg_temp.sv(k, 's', format($q$insert into public.careers_applications(job_id,candidate_id,submitted_first_name,submitted_last_name,submitted_email%s) values('{%s}','{%s_c}','Ana','Ficticia',%L%s) returning id$q$, xc, job, k, email, xv));
END $f$;
CREATE FUNCTION pg_temp.doc(k text, a text, n int) RETURNS void LANGUAGE sql AS $f$
 SELECT pg_temp.sv(k, 's', format($q${DI}) values('{%s}','44444444-4444-4444-8444-4444444444%s/55555555-5555-4555-8555-5555555555%s','cv.pdf','pdf',2048,repeat('d',64)) returning id$q$, a, lpad(n::text,2,'0'), lpad(n::text,2,'0'))) $f$;
CREATE FUNCTION pg_temp.rel(k text, n int) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN PERFORM pg_temp.app(k); PERFORM pg_temp.doc(k||'_d', k, n);
 PERFORM pg_temp.x('s', format($q${U}inspection_status='passed', inspection_engine='pdf-structure-v1' where id='{%s_d}'$q$, k));
 PERFORM pg_temp.x('s', format($q${U}scan_status='clean', scan_engine='clamav' where id='{%s_d}'$q$, k));
 PERFORM pg_temp.x('s', format($q${U}{REL} where id='{%s_d}'$q$, k));
END $f$;
CREATE FUNCTION pg_temp.gq(d text, a text, uid text, tok text, life text DEFAULT '60 seconds') RETURNS text LANGUAGE sql AS $f$
 SELECT format($q$insert into public.careers_download_grants(document_id,application_id,actor_user_id,token_sha256,expires_at) values('{%s}','{%s}','{%s}',repeat('%s',64),now()+interval '%s') returning id$q$, d, a, uid, tok, life) $f$;
CREATE FUNCTION pg_temp.use(g text) RETURNS text LANGUAGE sql AS $f$ SELECT format($q$update public.careers_download_grants set used_at=now() where id='{%s}' returning id$q$, g) $f$;
CREATE FUNCTION pg_temp.mj(slug text) RETURNS void LANGUAGE sql AS $f$
 SELECT pg_temp.x('aA', format($q$insert into public.careers_jobs(slug,title,client_id,location_display,summary,about_opportunity,mandate,responsibilities,candidate_profile,opportunity_offers,public_company_description,application_url,public_company_name,public_company_website,public_company_logo_url,salary_min,salary_max,salary_currency,salary_period,salary_notes)
 values('rehearsal-%s','Industrial Leader','{CL}','Mexico','Public summary','Context','Mandate','Responsibilities','Profile','Offers','Industrial company','https://example.com/apply','Secret Client','https://secret.example','https://secret.example/logo.png',100,200,'MXN','MONTH','Hidden note')$q$, slug)) $f$;
-- shared fixtures: staff roles for the temporary identities, four fictional vacancies, one fictional privacy notice version
SELECT set_config('r.t','setup',true);
SELECT pg_temp.x('p', $q$insert into public.careers_admin_users(user_id,role) values ('{A}','admin'),('{E}','editor'),('{L}','editor')$q$);
DO $$ DECLARE s text; BEGIN
 FOREACH s IN ARRAY ARRAY['open','closed','draft'] LOOP
  PERFORM pg_temp.x('aA', format($q$insert into public.careers_jobs(slug,title,location_display,summary,about_opportunity,mandate,responsibilities,candidate_profile,opportunity_offers,public_company_description,application_url) values('rehearsal-%s-role','Fictional Role','Mexico','S','A','M','R','P','O','D','https://example.com/apply')$q$, s));
  IF s <> 'draft' THEN PERFORM pg_temp.x('aA', format($q$update public.careers_jobs set status='active' where slug='rehearsal-%s-role'$q$, s)); END IF;
  PERFORM pg_temp.sv('j'||left(s,1), 'p', format($q$select id from public.careers_jobs where slug='rehearsal-%s-role'$q$, s));
 END LOOP;
 PERFORM pg_temp.x('aA', $q$update public.careers_jobs set status='closed' where id='{jc}'$q$);
 PERFORM pg_temp.sv('N', 'aA', $q$insert into public.careers_privacy_notices(version,language,effective_from,content_sha256,public_url) values('test-1','en',now(),repeat('b',64),'https://example.com/privacy') returning id$q$);
 PERFORM pg_temp.sv('C', 'aA', $q$insert into public.careers_clients(id,name,website,internal_notes) values ('{CL}','Secret Client','https://secret.example','Private note') returning id$q$);
END $$;
-- ===== ACCEPTANCE TESTS 01-17 =====
SELECT pg_temp.test('01', $t$
 DECLARE t text; BEGIN FOREACH t IN ARRAY pg_temp.nt() LOOP
  PERFORM pg_temp.f('n', 'select * from public.'||t, 'permission denied');
  PERFORM pg_temp.f('n', 'delete from public.'||t, 'permission denied'); END LOOP; END;
 PERFORM pg_temp.f('n', $q$insert into public.careers_applications(job_id) values('{jo}')$q$, 'permission denied');
$t$);
SELECT pg_temp.test('02', $t$
 DECLARE r text; BEGIN FOREACH r IN ARRAY ARRAY['n','aA'] LOOP
  PERFORM pg_temp.f(r, $q$select public.careers_apply_limit_hit('ip:{H}','1 hour',5)$q$, 'permission denied');
  PERFORM pg_temp.f(r, 'select public.careers_apply_limits_purge()', 'permission denied'); END LOOP; END;
 PERFORM pg_temp.f('n', 'select public.careers_actor()', 'permission denied');
$t$);
SELECT pg_temp.test('03', $t$
 DECLARE t text; BEGIN PERFORM pg_temp.app('a');
 FOREACH t IN ARRAY ARRAY['careers_candidates','careers_applications','careers_consents','careers_application_notes','careers_application_events','careers_data_requests','careers_erasure_log','careers_privacy_notices','careers_retention_settings'] LOOP
  PERFORM pg_temp.eq('aO', 'select count(*) from public.'||t, '0'); END LOOP;
 PERFORM pg_temp.eq('aO', 'select count(*) from (select id from public.careers_application_documents) d', '0');
 FOREACH t IN ARRAY ARRAY['careers_apply_limits','careers_upload_intents'] LOOP PERFORM pg_temp.f('aO', 'select * from public.'||t, 'permission denied'); END LOOP;
 FOREACH t IN ARRAY ARRAY['careers_download_grants','careers_job_runs'] LOOP PERFORM pg_temp.eq('aO', 'select count(*) from (select id from public.'||t||') q', '0'); END LOOP; END;
 PERFORM pg_temp.f('aO', $q$insert into public.careers_application_notes(application_id,body) values('{a}','x')$q$, 'row-level security');
 PERFORM pg_temp.eq('aO', $q$update public.careers_applications set status='hired' where id='{a}' returning id$q$, '');
 PERFORM pg_temp.eq('s', $q$select status from public.careers_applications where id='{a}'$q$, 'new');
$t$);
SELECT pg_temp.test('04', $t$
 DECLARE r text; BEGIN FOREACH r IN ARRAY ARRAY['aA','aE'] LOOP
  PERFORM pg_temp.f(r, $q$insert into public.careers_applications(job_id) values('{jo}')$q$, 'permission denied');
  PERFORM pg_temp.f(r, $q$insert into public.careers_candidates(first_name) values('X')$q$, 'permission denied'); END LOOP; END;
$t$);
SELECT pg_temp.test('05', $t$
 PERFORM pg_temp.app('a', 'jo', 'Ana.Fictional@Example.invalid ', ',status,reference', $q$,'hired','FORGED'$q$);
 PERFORM pg_temp.rx('s', $q$select reference||'|'||status||'|'||submitted_email_normalized from public.careers_applications where id='{a}'$q$, '^APP-\d{4}-[0-9A-F]{10}\|new\|ana\.fictional@example\.invalid$');
 PERFORM pg_temp.eq('s', $q$select event_type from public.careers_application_events where application_id='{a}'$q$, 'submitted');
$t$);
SELECT pg_temp.test('06', $t$
 DECLARE j text; BEGIN PERFORM pg_temp.cand('c'); FOREACH j IN ARRAY ARRAY['jc','jd'] LOOP
  PERFORM pg_temp.f('s', format($q$insert into public.careers_applications(job_id,candidate_id) values('{%s}','{c}')$q$, j), 'not accepting applications'); END LOOP; END;
 PERFORM pg_temp.ne('expired vacancy NOT EXECUTED: an active vacancy with a past expiry arises only as time passes; inside one transaction it would need the existing careers_jobs triggers switched off, which this rehearsal does not do');
$t$);
SELECT pg_temp.test('07', $t$
 PERFORM pg_temp.app('a', 'jo', 'Ana.Fictional@Example.invalid ', ',idempotency_key', $q$,'11111111-1111-4111-8111-111111111111'$q$); PERFORM pg_temp.cand('c');
 PERFORM pg_temp.f('s', $q$insert into public.careers_applications(job_id,candidate_id,idempotency_key) values('{jo}','{c}','11111111-1111-4111-8111-111111111111')$q$, 'duplicate key');
$t$);
SELECT pg_temp.test('08', $t$
 DECLARE s text; q text := $q$update public.careers_applications set status='%s' where id='{a}'$q$; BEGIN PERFORM pg_temp.app('a');
 FOREACH s IN ARRAY ARRAY['in_review','shortlisted','interview','new'] LOOP PERFORM pg_temp.x('aE', format(q, s)); END LOOP;
 FOREACH s IN ARRAY ARRAY['rejected','hired','withdrawn'] LOOP PERFORM pg_temp.f('aE', format(q, s), 'Only Admin may set or reopen'); END LOOP;
 PERFORM pg_temp.x('aA', format(q, 'rejected'));
 PERFORM pg_temp.f('aE', format(q, 'in_review'), 'Only Admin may set or reopen');
 FOREACH s IN ARRAY ARRAY['in_review','hired','withdrawn'] LOOP PERFORM pg_temp.x('aA', format(q, s)); END LOOP;
 PERFORM pg_temp.f('aA', format(q, 'archived'), 'violates check constraint'); END;
 PERFORM pg_temp.eq('s', $q$select count(*) from public.careers_application_events where application_id='{a}' and event_type='status_changed'$q$, '8');
 PERFORM pg_temp.eq('s', $q$select count(distinct actor_user_id) from public.careers_application_events where application_id='{a}' and event_type='status_changed'$q$, '2');
$t$);
SELECT pg_temp.test('09', $t$
 DECLARE cv text[]; BEGIN PERFORM pg_temp.app('a');
 FOREACH cv SLICE 1 IN ARRAY ARRAY[['submitted_email',$q$'x@example.invalid'$q$],['reference',$q$'APP-X'$q$],['job_id',$q$'{jc}'$q$],['comments',$q$'x'$q$],['retention_until','now()'],['anonymized_at','now()']] LOOP
  PERFORM pg_temp.f('aA', format($q$update public.careers_applications set %s=%s where id='{a}'$q$, cv[1], cv[2]), 'permission denied'); END LOOP; END;
 PERFORM pg_temp.f('s', $q$update public.careers_applications set reference='APP-X' where id='{a}'$q$, 'permanent');
$t$);
SELECT pg_temp.test('10', $t$
 PERFORM pg_temp.app('a');
 PERFORM pg_temp.x('s', $q$update public.careers_applications set anonymized_at=now(), submitted_email=null, submitted_first_name=null, submitted_last_name=null where id='{a}'$q$);
 PERFORM pg_temp.f('aA', $q$update public.careers_applications set status='in_review' where id='{a}'$q$, 'Anonymized applications cannot be changed');
 PERFORM pg_temp.eq('s', $q$select count(*) from public.careers_application_events where application_id='{a}' and event_type='anonymized'$q$, '1');
$t$);
SELECT pg_temp.test('11', $t$
 PERFORM pg_temp.cand('ex', 'existing@example.invalid'); PERFORM pg_temp.cand('ot', 'other@example.invalid');
 PERFORM pg_temp.sv('before', 's', $q$select md5(row_to_json(c)::text) from public.careers_candidates c where id='{ex}'$q$);
 PERFORM pg_temp.sv('a', 's', $q$insert into public.careers_applications(job_id,matched_candidate_id,match_status,submitted_first_name,submitted_email) values('{jo}','{ex}','suggested','Impostor','existing@example.invalid') returning id$q$);
 PERFORM pg_temp.eq('s', $q$select md5(row_to_json(c)::text) from public.careers_candidates c where id='{ex}'$q$, '{before}');
 PERFORM pg_temp.f('s', $q$insert into public.careers_applications(job_id,candidate_id,matched_candidate_id,match_status) values('{jo}','{ex}','{ex}','suggested')$q$, 'violates check constraint');
 PERFORM pg_temp.f('aE', $q$update public.careers_applications set candidate_id='{ex}', match_status='confirmed' where id='{a}'$q$, 'Only Admin may confirm or reject');
 PERFORM pg_temp.f('aA', $q$update public.careers_applications set candidate_id='{ot}', match_status='confirmed' where id='{a}'$q$, 'must use the suggested candidate');
 PERFORM pg_temp.x('aA', $q$update public.careers_applications set candidate_id='{ex}', match_status='confirmed' where id='{a}'$q$);
 PERFORM pg_temp.eq('s', $q$select md5(row_to_json(c)::text) from public.careers_candidates c where id='{ex}'$q$, '{before}');
 PERFORM pg_temp.eq('s', $q$select count(*) from public.careers_application_events where application_id='{a}' and event_type='match_confirmed'$q$, '1');
 PERFORM pg_temp.f('aA', $q$update public.careers_applications set candidate_id='{ot}', match_status='confirmed' where id='{a}'$q$, 'Only a suggested match can be decided');
$t$);
SELECT pg_temp.test('12', $t$
 PERFORM pg_temp.cand('c', 'before@example.invalid');
 PERFORM pg_temp.eq('aE', $q$update public.careers_candidates set first_name='Hacked' where id='{c}' returning id$q$, '');
 PERFORM pg_temp.eq('s', $q$select first_name||'|'||identity_verified from public.careers_candidates where id='{c}'$q$, 'Ana|false');
 PERFORM pg_temp.x('aA', $q$update public.careers_candidates set email=' After@Example.invalid', identity_verified=true where id='{c}'$q$);
 PERFORM pg_temp.eq('s', $q$select email_normalized||'|'||phone_normalized from public.careers_candidates where id='{c}'$q$, 'after@example.invalid|525500000000');
 PERFORM pg_temp.eq('s', $q$select (detail::text like '%"email"%' and detail::text like '%identity_verified%' and lower(detail::text) not like '%example.invalid%')::text from public.careers_application_events where candidate_id='{c}' and event_type='candidate_updated'$q$, 'true');
 PERFORM pg_temp.f('aA', $q$update public.careers_candidates set source='manual' where id='{c}'$q$, 'permission denied');
 PERFORM pg_temp.f('aA', $q$delete from public.careers_candidates where id='{c}'$q$, 'permission denied');
$t$);
SELECT pg_temp.test('13', $t$
 PERFORM pg_temp.sv('c', 's', $q$insert into public.careers_candidates(first_name,identity_verified) values('Ana',true) returning id$q$);
 PERFORM pg_temp.eq('s', $q$select identity_verified||'|'||talent_pool||'|'||retention_class from public.careers_candidates where id='{c}'$q$, 'false|false|recruitment');
$t$);
SELECT pg_temp.test('14', $t$
 DECLARE r text; BEGIN PERFORM pg_temp.app('a');
 PERFORM pg_temp.sv('n', 'aE', $q$insert into public.careers_application_notes(application_id,body) values('{a}','Fictional note') returning id$q$);
 PERFORM pg_temp.eq('s', $q$select author_user_id from public.careers_application_notes where id='{n}'$q$, '{E}');
 PERFORM pg_temp.f('aE', $q$insert into public.careers_application_notes(application_id,body,author_user_id) values('{a}','x','{A}')$q$, 'permission denied');
 PERFORM pg_temp.f('aE', $q$insert into public.careers_application_notes(application_id,body) values('{a}','   ')$q$, 'violates check constraint');
 FOREACH r IN ARRAY ARRAY['aA','aE'] LOOP
  PERFORM pg_temp.f(r, $q$update public.careers_application_notes set body='x' where id='{n}'$q$, 'permission denied');
  PERFORM pg_temp.f(r, $q$delete from public.careers_application_notes where id='{n}'$q$, 'permission denied'); END LOOP; END;
 PERFORM pg_temp.f('s', $q$delete from public.careers_application_notes where id='{n}'$q$, 'permission denied');
 PERFORM pg_temp.f('s', $q$update public.careers_application_notes set author_user_id='{A}' where id='{n}'$q$, 'permission denied');
 PERFORM pg_temp.f('p', $q$delete from public.careers_application_notes where id='{n}'$q$, 'append-only');
 PERFORM pg_temp.f('p', $q$update public.careers_application_notes set author_user_id='{A}' where id='{n}'$q$, 'append-only');
 PERFORM pg_temp.eq('s', $q$select count(*) from public.careers_application_events where application_id='{a}' and event_type='note_added'$q$, '1');
$t$);
SELECT pg_temp.test('15', $t$
 DECLARE r text; BEGIN PERFORM pg_temp.app('a'); FOREACH r IN ARRAY ARRAY['aA','aE'] LOOP
  PERFORM pg_temp.f(r, $q$insert into public.careers_application_events(application_id,event_type) values('{a}','forged')$q$, 'permission denied');
  PERFORM pg_temp.f(r, $q$update public.careers_application_events set event_type='x'$q$, 'permission denied');
  PERFORM pg_temp.f(r, 'delete from public.careers_application_events', 'permission denied'); END LOOP; END;
 PERFORM pg_temp.f('s', $q$update public.careers_application_events set event_type='x' where application_id='{a}'$q$, 'permission denied');
 PERFORM pg_temp.f('s', $q$delete from public.careers_application_events where application_id='{a}'$q$, 'permission denied');
 PERFORM pg_temp.f('p', $q$update public.careers_application_events set event_type='x' where application_id='{a}'$q$, 'append-only');
 PERFORM pg_temp.f('p', $q$delete from public.careers_application_events where application_id='{a}'$q$, 'append-only');
$t$);
SELECT pg_temp.test('16', $t$
 DECLARE row text := $q$insert into public.careers_consents(application_id,candidate_id,purpose,action,notice_id,language,provenance) values('{a}','{a_c}','talent_pool','%s','{N}','en','staff_recorded')$q$; BEGIN
 PERFORM pg_temp.app('a');
 PERFORM pg_temp.x('s', $q$insert into public.careers_consents(application_id,candidate_id,purpose,action,notice_id,language) values('{a}','{a_c}','recruitment','granted','{N}','en'),('{a}','{a_c}','talent_pool','declined','{N}','en')$q$);
 PERFORM pg_temp.eq('s', $q$select talent_pool::text from public.careers_candidates where id='{a_c}'$q$, 'false');
 PERFORM pg_temp.f('aA', format(row, 'granted'), 'row-level security');
 PERFORM pg_temp.f('aE', format(row, 'withdrawn'), 'row-level security');
 PERFORM pg_temp.sv('cid', 'aA', format(row, 'withdrawn')||' returning id'); END;
 PERFORM pg_temp.eq('s', $q$select recorded_by from public.careers_consents where id='{cid}'$q$, '{A}');
 PERFORM pg_temp.f('s', $q$update public.careers_consents set action='granted' where id='{cid}'$q$, 'permission denied');
 PERFORM pg_temp.f('s', $q$delete from public.careers_consents where id='{cid}'$q$, 'permission denied');
 PERFORM pg_temp.f('p', $q$update public.careers_consents set action='granted' where id='{cid}'$q$, 'append-only');
 PERFORM pg_temp.f('p', $q$delete from public.careers_consents where id='{cid}'$q$, 'append-only');
 PERFORM pg_temp.f('s', $q$insert into public.careers_consents(application_id,purpose,action,notice_id,language) values('{a}','recruitment','granted','00000000-0000-0000-0000-000000000000','en')$q$, 'foreign key');
 PERFORM pg_temp.eq('s', $q$select count(*) from public.careers_application_events where application_id='{a}' and event_type like 'consent_%'$q$, '3');
$t$);
SELECT pg_temp.test('17', $t$
 DECLARE ins text := $q$insert into public.careers_privacy_notices(version,language,effective_from,content_sha256,public_url) values('%s','es',now(),repeat('c',64),'https://example.com/aviso')$q$; BEGIN
 PERFORM pg_temp.f('aE', format(ins, 'v-ed'), 'row-level security');
 PERFORM pg_temp.x('aA', format(ins, 'v-ad'));
 PERFORM pg_temp.f('aA', format(ins, 'v-ad'), 'duplicate key'); END;
 PERFORM pg_temp.f('aA', $q$update public.careers_privacy_notices set version='x'$q$, 'permission denied');
 PERFORM pg_temp.f('s', $q$update public.careers_privacy_notices set version='x'$q$, 'permission denied');
 PERFORM pg_temp.f('p', $q$update public.careers_privacy_notices set version='x'$q$, 'append-only');
$t$);
-- ===== ACCEPTANCE TESTS 18-32 =====
SELECT pg_temp.test('18', $t$
 DECLARE s text; p text := '22222222-2222-4222-8222-222222222222/33333333-3333-4333-8333-33333333333'; BEGIN PERFORM pg_temp.app('a');
 PERFORM pg_temp.sv('d', 's', $q${DI}) values('{a}','22222222-2222-4222-8222-222222222222/33333333-3333-4333-8333-333333333333','cv.pdf','pdf',1024,repeat('d',64)) returning id$q$);
 PERFORM pg_temp.eq('s', $q$select bucket||'|'||inspection_status||'|'||scan_status from public.careers_application_documents where id='{d}'$q$, 'careers-cv-quarantine|pending|pending');
 PERFORM pg_temp.eq('aE', $q$select inspection_status||'|'||scan_status from public.careers_application_documents where id='{d}'$q$, 'pending|pending');
 FOREACH s IN ARRAY ARRAY['storage_path','sha256','bucket','scan_engine','inspection_engine','*'] LOOP PERFORM pg_temp.f('aA', 'select '||s||' from public.careers_application_documents', 'permission denied'); END LOOP;
 PERFORM pg_temp.f('aA', $q${U}scan_status='clean' where id='{d}'$q$, 'permission denied');
 PERFORM pg_temp.f('aA', $q${U}inspection_status='passed' where id='{d}'$q$, 'permission denied');
 FOREACH s IN ARRAY ARRAY[$q${REL}$q$, $q$bucket='careers-cv'$q$, 'released_at=now()', $q$inspection_status='passed'$q$, $q$scan_status='clean'$q$] LOOP
  PERFORM pg_temp.f('s', '{U}'||s||$q$ where id='{d}'$q$, 'violates check constraint'); END LOOP;
 PERFORM pg_temp.x('s', $q${U}inspection_status='passed', inspection_engine='pdf-structure-v1' where id='{d}'$q$);
 FOREACH s IN ARRAY ARRAY[$q$'pending'$q$, $q$'infected', scan_engine='clamav'$q$, $q$'failed'$q$] LOOP
  PERFORM pg_temp.f('s', $q${U}bucket='careers-cv', scan_status=$q$||s||$q$, released_at=now() where id='{d}'$q$, 'violates check constraint'); END LOOP;
 PERFORM pg_temp.f('s', $q${U}{REL} where id='{d}'$q$, 'violates check constraint');
 PERFORM pg_temp.x('s', $q${U}scan_status='clean', scan_engine='clamav' where id='{d}'$q$);
 PERFORM pg_temp.x('s', $q${U}{REL} where id='{d}'$q$);
 PERFORM pg_temp.eq('s', $q$select (inspected_at is not null)||'|'||(scanned_at is not null)||'|'||(released_at is not null) from public.careers_application_documents where id='{d}'$q$, 'true|true|true');
 PERFORM pg_temp.f('s', $q${DI}) values('{a}','$q$||p||$q$4','big.pdf','pdf',10485761,repeat('d',64))$q$, 'violates check constraint');
 PERFORM pg_temp.f('s', $q${DI}) values('{a}','cv/ana-ficticia.pdf','cv.pdf','pdf',10,repeat('d',64))$q$, 'violates check constraint');
 PERFORM pg_temp.f('s', $q${DI}) values('{a}','$q$||p||$q$5','cv.exe','exe',10,repeat('d',64))$q$, 'violates check constraint');
 PERFORM pg_temp.f('s', $q${DI}) values('{a}','$q$||p||$q$6','cv.docx','docx',10,repeat('d',64))$q$, 'violates check constraint'); END;
 PERFORM pg_temp.f('s', $q${U}scan_engine='other' where id='{d}'$q$, 'A scan verdict is final');
 PERFORM pg_temp.f('s', $q${U}inspection_engine='other' where id='{d}'$q$, 'An inspection result is final');
 PERFORM pg_temp.f('s', $q${U}released_at=now()-interval '1 day' where id='{d}'$q$, 'A release cannot be altered');
 PERFORM pg_temp.eq('s', $q${EV} application_id='{a}' and event_type like 'document_%'$q$, 'document_inspection_passed,document_received,document_released,document_scan_clean');
$t$);
SELECT pg_temp.test('19', $t$
 DECLARE i int; BEGIN FOR i IN 1..3 LOOP PERFORM pg_temp.eq('s', $q$select public.careers_apply_limit_hit('email:$q$||repeat('e',64)||$q$','1 hour',2)::text$q$, CASE WHEN i < 3 THEN 'true' ELSE 'false' END); END LOOP; END;
 PERFORM pg_temp.f('s', $q$select public.careers_apply_limit_hit('203.0.113.9','1 hour',2)$q$, 'violates check constraint');
 PERFORM pg_temp.f('s', $q$select public.careers_apply_limit_hit('ana@example.invalid','1 hour',2)$q$, 'violates check constraint');
 PERFORM pg_temp.f('s', $q$select public.careers_apply_limit_hit('email:$q$||repeat('e',64)||$q$','1 second',2)$q$, 'Invalid limit window');
$t$);
SELECT pg_temp.test('20', $t$
 DECLARE i int; y int := 0; BEGIN FOR i IN 1..40 LOOP IF pg_temp.v('s', $q$select public.careers_apply_limit_hit('ip:$q$||repeat('f',64)||$q$','1 day',25)::text$q$) = 'true' THEN y := y + 1; END IF; END LOOP;
 PERFORM pg_temp.c(y = 25, 'sequential: allowed '||y||' of 40, expected 25'); END;
 PERFORM pg_temp.eq('s', $q$select sum(hits) from public.careers_apply_limits where bucket='ip:$q$||repeat('f',64)||$q$'$q$, '40');
 PERFORM pg_temp.ne('16 parallel sessions NOT EXECUTED: a rolled-back transaction is one session');
$t$);
SELECT pg_temp.test('21', $t$
 PERFORM pg_temp.x('s', $q$insert into public.careers_apply_limits(bucket,window_start,hits,expires_at) values('ip:$q$||repeat('9',64)||$q$',now()-interval '3 days',4,now()-interval '1 day'),('ip:$q$||repeat('9',64)||$q$',now(),1,now()+interval '1 day')$q$);
 PERFORM pg_temp.c(pg_temp.v('s', 'select public.careers_apply_limits_purge()')::int >= 1, 'purge removed nothing');
 PERFORM pg_temp.eq('s', $q$select count(*) from public.careers_apply_limits where bucket='ip:$q$||repeat('9',64)||$q$'$q$, '1');
$t$);
SELECT pg_temp.test('22', $t$
 PERFORM pg_temp.app('a');
 PERFORM pg_temp.x('s', $q$insert into public.careers_email_outbox(application_id,kind) values('{a}','candidate_confirmation'),('{a}','team_notification')$q$);
 PERFORM pg_temp.f('s', $q$insert into public.careers_email_outbox(application_id,kind) values('{a}','candidate_confirmation')$q$, 'duplicate key');
 PERFORM pg_temp.eq('aE', $q$select count(*) from (select status from public.careers_email_outbox where application_id='{a}') q$q$, '2');
 PERFORM pg_temp.f('aA', 'select provider_message_id from public.careers_email_outbox', 'permission denied');
 PERFORM pg_temp.f('aA', $q$update public.careers_email_outbox set status='sent'$q$, 'permission denied');
 PERFORM pg_temp.eq('p', $q$select count(*) from pg_attribute where attrelid='public.careers_email_outbox'::regclass and attnum>0 and attname ~ 'email|recipient|body|subject|attachment'$q$, '0');
$t$);
SELECT pg_temp.test('23', $t$
 PERFORM pg_temp.app('a');
 PERFORM pg_temp.f('aE', $q$insert into public.careers_data_requests(candidate_id,request_type) values('{a_c}','deletion') returning id$q$, 'row-level security');
 PERFORM pg_temp.sv('r', 'aA', $q$insert into public.careers_data_requests(candidate_id,request_type) values('{a_c}','deletion') returning id$q$);
 PERFORM pg_temp.eq('aE', 'select count(*) from public.careers_data_requests', '0');
 PERFORM pg_temp.x('aA', $q$update public.careers_data_requests set status='completed', outcome_note='Fictional outcome' where id='{r}'$q$);
 PERFORM pg_temp.eq('s', $q$select (completed_at is not null)||'|'||handled_by||'|'||created_by from public.careers_data_requests where id='{r}'$q$, 'true|{A}|{A}');
 PERFORM pg_temp.f('aA', $q$update public.careers_data_requests set request_type='access' where id='{r}'$q$, 'permission denied');
 PERFORM pg_temp.eq('s', $q${EV} candidate_id='{a_c}' and event_type like 'data_request%'$q$, 'data_request_completed,data_request_opened');
$t$);
SELECT pg_temp.test('24', $t$
 PERFORM pg_temp.eq('s', $q$select recruitment_months||'|'||talent_pool_months from public.careers_retention_settings$q$, '12|24');
 PERFORM pg_temp.eq('aE', 'update public.careers_retention_settings set recruitment_months=1 returning id', '');
 PERFORM pg_temp.f('aA', 'update public.careers_retention_settings set recruitment_months=0', 'violates check constraint');
 PERFORM pg_temp.x('aA', 'update public.careers_retention_settings set recruitment_months=18');
 PERFORM pg_temp.eq('s', $q$select recruitment_months||'|'||updated_by from public.careers_retention_settings$q$, '18|{A}');
 PERFORM pg_temp.x('aA', 'update public.careers_retention_settings set recruitment_months=12');
 PERFORM pg_temp.f('s', 'insert into public.careers_retention_settings(id) values(true)', 'permission denied');
 PERFORM pg_temp.f('s', 'delete from public.careers_retention_settings', 'permission denied');
 PERFORM pg_temp.f('p', 'insert into public.careers_retention_settings(id) values(true)', 'duplicate key');
 PERFORM pg_temp.f('p', 'delete from public.careers_retention_settings', 'append-only');
$t$);
SELECT pg_temp.test('25', $t$
 PERFORM pg_temp.app('a');
 PERFORM pg_temp.x('s', $q$insert into public.careers_erasure_log(candidate_id,scope,reason) values('{a_c}','full','data_request')$q$);
 PERFORM pg_temp.eq('aE', 'select count(*) from public.careers_erasure_log', '0');
 PERFORM pg_temp.c(pg_temp.v('aA', 'select count(*) from public.careers_erasure_log')::int >= 1, 'Admin cannot read the erasure ledger');
 PERFORM pg_temp.f('aA', $q$insert into public.careers_erasure_log(candidate_id,scope,reason) values('{a_c}','full','manual')$q$, 'permission denied');
 PERFORM pg_temp.f('s', 'delete from public.careers_erasure_log', 'permission denied');
 PERFORM pg_temp.f('p', 'delete from public.careers_erasure_log', 'append-only');
$t$);
SELECT pg_temp.test('26', $t$
 DECLARE t text; BEGIN
 PERFORM pg_temp.eq('p', $q$select count(*) from pg_class c where c.relnamespace='public'::regnamespace and c.relname = any(pg_temp.nt()) and c.relrowsecurity and c.relforcerowsecurity$q$, '15');
 PERFORM pg_temp.eq('p', $q$select count(*) from information_schema.role_table_grants where grantee in ('anon','PUBLIC') and table_name like 'careers_%'$q$, '0');
 PERFORM pg_temp.eq('p', $q$select count(*) from information_schema.column_privileges where grantee in ('anon','PUBLIC') and table_name like 'careers_%'$q$, '0');
 PERFORM pg_temp.eq('p', $q$select count(*) from pg_auth_members m join pg_roles r on r.oid=m.roleid where r.rolname like 'sync_careers%' and (m.set_option or m.inherit_option)$q$, '0');
 PERFORM pg_temp.eq('p', $q$select rolcanlogin::text||rolbypassrls::text||rolsuper::text from pg_roles where rolname='sync_careers_app_audit_writer'$q$, 'falsefalsefalse');
 PERFORM pg_temp.eq('p', $q$select has_schema_privilege('sync_careers_app_audit_writer','public','CREATE')::text$q$, 'false');
 PERFORM pg_temp.eq('p', $q$select string_agg(p.proname||':'||r.rolname,',' order by p.proname) from pg_proc p join pg_roles r on r.oid=p.proowner where p.prosecdef and p.pronamespace='public'::regnamespace$q$,
  'careers_app_audit:sync_careers_app_audit_writer,careers_public_jobs:sync_careers_public_reader,careers_role:sync_careers_role_reader,careers_sync_public_and_audit:sync_careers_audit_writer');
 FOREACH t IN ARRAY ARRAY['careers_candidates','careers_applications','careers_application_documents','careers_consents','careers_application_notes'] LOOP
  PERFORM pg_temp.eq('p', format($q$select has_table_privilege('sync_careers_app_audit_writer','public.%s','SELECT')::text$q$, t), 'false'); END LOOP; END;
 PERFORM pg_temp.eq('p', $q$select string_agg(table_name||':'||privilege_type, ',') from information_schema.role_table_grants where grantee='sync_careers_app_audit_writer'$q$, 'careers_application_events:INSERT');
 PERFORM pg_temp.eq('p', $q$select count(*) from pg_proc p where p.pronamespace='public'::regnamespace and proname like 'careers_%' and (proconfig is null or not 'search_path=pg_catalog' = any(proconfig))$q$, '0');
 PERFORM pg_temp.eq('p', $q$select count(*) from pg_proc p where p.pronamespace='public'::regnamespace and proname in ('careers_validate_application','careers_validate_candidate','careers_stamp_staff_row','careers_block_change','careers_guard_note','careers_app_audit','careers_apply_limit_hit','careers_apply_limits_purge','careers_actor','careers_guard_document','careers_guard_download_grant','careers_job_start','careers_job_finish') and (has_function_privilege('anon', p.oid, 'EXECUTE') or has_function_privilege('public', p.oid, 'EXECUTE'))$q$, '0');
$t$);
SELECT pg_temp.test('27', $t$
 DECLARE s text; BEGIN PERFORM pg_temp.app('a'); PERFORM pg_temp.doc('d', 'a', 1);
 PERFORM pg_temp.x('s', $q${U}scan_status='failed', scan_attempts=6 where id='{d}'$q$);
 PERFORM pg_temp.f('s', $q${U}scan_status='clean', scan_engine='clamav' where id='{d}'$q$, 'A scan verdict is final');
 PERFORM pg_temp.f('s', $q${U}{REL} where id='{d}'$q$, 'violates check constraint');
 PERFORM pg_temp.f('s', $q${U}backed_up_at=now() where id='{d}'$q$, 'violates check constraint');
 PERFORM pg_temp.x('s', $q${U}scan_status='pending' where id='{d}'$q$);
 PERFORM pg_temp.f('s', $q${U}scan_attempts=0 where id='{d}'$q$, 'Scan attempts cannot be reset');
 PERFORM pg_temp.f('s', $q${U}scan_attempts=13 where id='{d}'$q$, 'violates check constraint');
 PERFORM pg_temp.x('s', $q${U}scan_status='infected', scan_engine='clamav' where id='{d}'$q$);
 FOREACH s IN ARRAY ARRAY['clean','pending','failed'] LOOP PERFORM pg_temp.f('s', format($q${U}scan_status='%s' where id='{d}'$q$, s), 'A scan verdict is final'); END LOOP;
 PERFORM pg_temp.f('s', $q${U}sha256=repeat('e',64) where id='{d}'$q$, 'Document identity is permanent');
 PERFORM pg_temp.rel('b', 2);
 PERFORM pg_temp.f('s', $q${U}bucket='careers-cv-quarantine' where id='{b_d}'$q$, 'cannot return to quarantine');
 PERFORM pg_temp.f('s', $q${U}scan_status='pending' where id='{b_d}'$q$, 'A scan verdict is final');
 FOREACH s IN ARRAY ARRAY['aA','aE'] LOOP
  PERFORM pg_temp.f(s, $q${U}scan_status='clean' where id='{d}'$q$, 'permission denied');
  PERFORM pg_temp.f(s, 'select scan_last_error_code, backed_up_at from public.careers_application_documents', 'permission denied'); END LOOP; END;
$t$);
SELECT pg_temp.test('28', $t$
 PERFORM pg_temp.app('a'); PERFORM pg_temp.doc('d', 'a', 3);
 PERFORM pg_temp.f('s', $q${DI}) values('{a}','44444444-4444-4444-8444-444444444499/55555555-5555-4555-8555-555555555599','cv2.pdf','pdf',10,repeat('d',64))$q$, 'duplicate key');
$t$);
SELECT pg_temp.test('29', $t$
 DECLARE s text; ev text := $q$select string_agg(event_type||':'||actor_user_id, ',' order by event_type) from public.careers_application_events where application_id='{b}' and event_type like 'cv_download_%'$q$;
  ex text := $q$update public.careers_download_grants set expires_at=now()+interval '1 day' where id='{g}'$q$; BEGIN
 PERFORM pg_temp.app('a'); PERFORM pg_temp.doc('d', 'a', 4);
 PERFORM pg_temp.f('s', pg_temp.gq('d','a','A','1'), 'Only a clean, released document');
 PERFORM pg_temp.x('s', $q${U}scan_status='failed' where id='{d}'$q$);
 PERFORM pg_temp.f('s', pg_temp.gq('d','a','A','1'), 'Only a clean, released document');
 PERFORM pg_temp.x('s', $q${U}scan_status='pending' where id='{d}'$q$);
 PERFORM pg_temp.x('s', $q${U}scan_status='clean', scan_engine='clamav' where id='{d}'$q$);
 PERFORM pg_temp.f('s', pg_temp.gq('d','a','A','1'), 'Only a clean, released document');
 PERFORM pg_temp.x('s', $q${U}inspection_status='passed', inspection_engine='pdf-structure-v1' where id='{d}'$q$);
 PERFORM pg_temp.f('s', pg_temp.gq('d','a','A','1'), 'Only a clean, released document');
 PERFORM pg_temp.rel('b', 5);
 PERFORM pg_temp.f('s', pg_temp.gq('b_d','a','E','2'), 'Only a clean, released document');
 PERFORM pg_temp.f('s', pg_temp.gq('b_d','b','O','2'), 'active Careers staff only');
 PERFORM pg_temp.f('s', pg_temp.gq('b_d','b','E','2','10 minutes'), 'Invalid download grant lifetime');
 PERFORM pg_temp.f('aA', pg_temp.gq('b_d','b','A','3'), 'permission denied');
 PERFORM pg_temp.f('aE', pg_temp.gq('b_d','b','E','3'), 'permission denied');
 PERFORM pg_temp.f('n', 'select * from public.careers_download_grants', 'permission denied');
 PERFORM pg_temp.sv('g', 's', pg_temp.gq('b_d','b','E','2'));
 PERFORM pg_temp.f('aA', 'select token_sha256 from public.careers_download_grants', 'permission denied');
 FOREACH s IN ARRAY ARRAY['aE','aA'] LOOP PERFORM pg_temp.eq(s, $q$select count(*) from (select id from public.careers_download_grants where id='{g}') q$q$, '1'); END LOOP;
 PERFORM pg_temp.eq('aO', 'select count(*) from (select id from public.careers_download_grants) q', '0');
 PERFORM pg_temp.f('s', ex, 'permission denied'); PERFORM pg_temp.f('aE', ex, 'permission denied'); PERFORM pg_temp.f('pE', ex, 'cannot be altered');
 PERFORM pg_temp.f('s', $q$delete from public.careers_download_grants where id='{g}'$q$, 'permission denied');
 PERFORM pg_temp.eq('s', ev, 'cv_download_authorized:{E}');
 PERFORM pg_temp.eq('aE', pg_temp.use('g'), '{g}');
 PERFORM pg_temp.eq('s', ev, 'cv_download_authorized:{E},cv_download_started:{E}');
 PERFORM pg_temp.f('aE', pg_temp.use('g'), 'can be used once');
 PERFORM pg_temp.x('s', $q${U}deleted_at=now() where id='{b_d}'$q$);
 PERFORM pg_temp.f('s', pg_temp.gq('b_d','b','A','5'), 'Only a clean, released document'); END;
$t$);
SELECT pg_temp.test('30', $t$
 DECLARE r text; BEGIN
 PERFORM pg_temp.sv('run', 's', $q$select public.careers_job_start('email_retry','5 minutes')$q$);
 PERFORM pg_temp.c(pg_temp.sub('{run}') ~ '^[0-9a-f-]{36}$', 'no run id');
 PERFORM pg_temp.eq('s', $q$select public.careers_job_start('email_retry','5 minutes')$q$, '');
 PERFORM pg_temp.rx('s', $q$select public.careers_job_start('scan_retry','5 minutes')$q$, '^[0-9a-f-]{36}$');
 PERFORM pg_temp.eq('s', $q$select public.careers_job_finish('{run}',true,3,0,null)::text$q$, 'true');
 PERFORM pg_temp.eq('s', $q$select public.careers_job_finish('{run}',false,0,9,'late')::text$q$, 'false');
 PERFORM pg_temp.eq('s', $q$select status||processed from public.careers_job_runs where id='{run}'$q$, 'succeeded3');
 PERFORM pg_temp.sv('crashed', 's', $q$select public.careers_job_start('email_retry','5 minutes')$q$);
 PERFORM pg_temp.x('p', $q$update public.careers_job_runs set lock_expires_at=now()-interval '1 second' where id='{crashed}'$q$);
 PERFORM pg_temp.rx('s', $q$select public.careers_job_start('email_retry','5 minutes')$q$, '^[0-9a-f-]{36}$');
 PERFORM pg_temp.eq('s', $q$select status||':'||error_code from public.careers_job_runs where id='{crashed}'$q$, 'abandoned:lock_expired');
 PERFORM pg_temp.rx('s', $q$select public.careers_job_start('cv_backup','5 minutes')$q$, '^[0-9a-f-]{36}$');
 PERFORM pg_temp.eq('s', $q$select public.careers_job_start('cv_backup','5 minutes')$q$, '');
 PERFORM pg_temp.ne('20 parallel starts NOT EXECUTED: a rolled-back transaction is one session');
 PERFORM pg_temp.f('s', $q$select public.careers_job_start('anything_else','5 minutes')$q$, 'violates check constraint');
 PERFORM pg_temp.f('s', $q$select public.careers_job_start('email_retry','2 hours')$q$, 'Invalid maximum runtime');
 FOREACH r IN ARRAY ARRAY['n','aA'] LOOP
  PERFORM pg_temp.f(r, $q$select public.careers_job_start('email_retry','5 minutes')$q$, 'permission denied');
  PERFORM pg_temp.f(r, $q$select public.careers_job_finish('{run}',true,0,0,null)$q$, 'permission denied'); END LOOP; END;
 PERFORM pg_temp.c(pg_temp.v('aA', 'select count(*) from public.careers_job_runs') <> '0', 'Admin cannot see runs');
 PERFORM pg_temp.eq('aE', 'select count(*) from public.careers_job_runs', '0');
 PERFORM pg_temp.f('aA', $q$update public.careers_job_runs set status='succeeded'$q$, 'permission denied');
$t$);
SELECT pg_temp.test('31', $t$
 PERFORM pg_temp.app('a'); PERFORM pg_temp.x('s', $q$insert into public.careers_email_outbox(application_id,kind) values('{a}','team_notification')$q$);
 PERFORM pg_temp.x('s', $q$update public.careers_email_outbox set attempts=12, status='dead' where application_id='{a}'$q$);
 PERFORM pg_temp.f('s', $q$update public.careers_email_outbox set attempts=13 where application_id='{a}'$q$, 'violates check constraint');
$t$);
SELECT pg_temp.test('32', $t$
 PERFORM pg_temp.eq('p', 'select rolsuper::text from pg_roles where rolname=current_user', 'false');
 PERFORM pg_temp.c(pg_temp.v('p', $q$select count(*) from pg_default_acl d join pg_namespace n on n.oid=d.defaclnamespace where n.nspname='public' and defaclacl::text like '%anon=%'$q$)::int >= 1, 'no hosted default privileges found');
 PERFORM pg_temp.eq('p', $q$select count(*) from pg_class c where c.relnamespace='public'::regnamespace and c.relname = any(pg_temp.nt()) and has_any_column_privilege('anon', c.oid, 'SELECT,INSERT,UPDATE,REFERENCES')$q$, '0');
 PERFORM pg_temp.eq('p', $q$select count(*) from pg_class c where c.relnamespace='public'::regnamespace and c.relname = any(pg_temp.nt()) and has_table_privilege('anon', c.oid, 'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER')$q$, '0');
 PERFORM pg_temp.eq('p', $q$select count(*) from pg_class c where c.relnamespace='public'::regnamespace and c.relname in ('careers_apply_limits','careers_upload_intents') and has_table_privilege('authenticated', c.oid, 'SELECT,INSERT,UPDATE,DELETE,TRUNCATE')$q$, '0');
 PERFORM pg_temp.eq('p', $q$select count(*) from pg_class c where c.relnamespace='public'::regnamespace and c.relname = any(pg_temp.nt()) and has_table_privilege('authenticated', c.oid, 'DELETE,TRUNCATE')$q$, '0');
$t$);
-- ===== ACCEPTANCE TESTS 33-42 (corrections from the independent review) =====
SELECT pg_temp.test('33', $t$
 DECLARE cv text[]; r text; BEGIN PERFORM pg_temp.app('a');
 FOREACH cv SLICE 1 IN ARRAY ARRAY[[',bucket,inspection_status,inspection_engine,inspected_at,scan_status,scan_engine,scanned_at,released_at', $q$,'careers-cv','passed','x',now(),'clean','x',now(),now()$q$],
  [',scan_status,scan_engine,scanned_at', $q$,'clean','x',now()$q$], [',inspection_status,inspection_engine,inspected_at', $q$,'passed','x',now()$q$], [',scan_status,scan_engine,scanned_at', $q$,'infected','x',now()$q$],
  [',scan_status', $q$,'failed'$q$], [',scan_attempts', ',3'], [',deleted_at', ',now()'], [',backed_up_at', ',now()'], [',scan_engine', $q$,'x'$q$]] LOOP
  FOREACH r IN ARRAY ARRAY['s','p'] LOOP
   PERFORM pg_temp.f(r, '{DI}'||cv[1]||$q$) values('{a}','66666666-6666-4666-8666-666666666601/77777777-7777-4777-8777-777777777701','cv.pdf','pdf',10,repeat('d',64)$q$||cv[2]||')', 'starts in quarantine with both checks pending');
  END LOOP; END LOOP; END;
 PERFORM pg_temp.eq('s', $q$select count(*) from public.careers_application_documents where application_id='{a}'$q$, '0');
$t$);
SELECT pg_temp.test('34', $t$
 DECLARE i text; s text; n int := 10; BEGIN
 FOREACH i IN ARRAY ARRAY['pending','passed','rejected'] LOOP FOREACH s IN ARRAY ARRAY['pending','clean','infected','failed'] LOOP
  PERFORM pg_temp.app('a'); PERFORM pg_temp.doc('d', 'a', n); n := n + 1;
  IF i <> 'pending' THEN PERFORM pg_temp.x('s', format($q${U}inspection_status='%s', inspection_engine='pdf-structure-v1' where id='{d}'$q$, i)); END IF;
  IF s <> 'pending' THEN PERFORM pg_temp.x('s', format($q${U}scan_status='%s'%s where id='{d}'$q$, s, CASE WHEN s <> 'failed' THEN $q$, scan_engine='clamav'$q$ ELSE '' END)); END IF;
  IF i = 'passed' AND s = 'clean' THEN PERFORM pg_temp.x('s', $q${U}{REL} where id='{d}'$q$); PERFORM pg_temp.c(true);
  ELSE PERFORM pg_temp.f('s', $q${U}{REL} where id='{d}'$q$, 'violates check constraint'); PERFORM pg_temp.f('p', $q${U}{REL} where id='{d}'$q$, 'violates check constraint'); END IF;
 END LOOP; END LOOP; END;
 PERFORM pg_temp.app('a'); PERFORM pg_temp.doc('d', 'a', 30);
 PERFORM pg_temp.x('s', $q${U}inspection_status='rejected', inspection_engine='pdf-structure-v1' where id='{d}'$q$);
 PERFORM pg_temp.f('s', $q${U}inspection_status='passed', scan_status='clean', scan_engine='clamav', {REL} where id='{d}'$q$, 'An inspection result is final');
 PERFORM pg_temp.f('s', $q${U}inspected_at=now()-interval '1 day' where id='{d}'$q$, 'An inspection result is final');
 PERFORM pg_temp.app('a'); PERFORM pg_temp.doc('d', 'a', 31);
 PERFORM pg_temp.x('s', $q${U}inspection_status='passed', inspection_engine='pdf-structure-v1', scan_status='clean', scan_engine='clamav', deleted_at=now() where id='{d}'$q$);
 PERFORM pg_temp.f('s', $q${U}{REL} where id='{d}'$q$, 'A deleted document cannot be released');
$t$);
SELECT pg_temp.test('35', $t$
 PERFORM pg_temp.rel('a', 40); PERFORM pg_temp.sv('g', 's', pg_temp.gq('a_d','a','L','a'));
 PERFORM pg_temp.x('p', $q$update public.careers_admin_users set active=false where user_id='{L}'$q$);
 PERFORM pg_temp.eq('aL', pg_temp.use('g'), '');
 PERFORM pg_temp.f('pL', pg_temp.use('g'), 'usable by active Careers staff only');
 PERFORM pg_temp.eq('s', $q$select (used_at is null)::text from public.careers_download_grants where id='{g}'$q$, 'true');
 PERFORM pg_temp.f('s', pg_temp.gq('a_d','a','L','b'), 'active Careers staff only');
 PERFORM pg_temp.x('p', $q$update public.careers_admin_users set active=true where user_id='{L}'$q$);
$t$);
SELECT pg_temp.test('36', $t$
 PERFORM pg_temp.rel('a', 41); PERFORM pg_temp.sv('g', 's', pg_temp.gq('a_d','a','E','c'));
 PERFORM pg_temp.x('s', $q${U}deleted_at=now() where id='{a_d}'$q$);
 PERFORM pg_temp.f('aE', pg_temp.use('g'), 'Only a clean, released document');
 PERFORM pg_temp.eq('s', $q$select (used_at is null)::text from public.careers_download_grants where id='{g}'$q$, 'true');
$t$);
SELECT pg_temp.test('37', $t$
 PERFORM pg_temp.rel('a', 42); PERFORM pg_temp.sv('g', 's', pg_temp.gq('a_d','a','E','d'));
 PERFORM pg_temp.eq('aA', pg_temp.use('g'), ''); PERFORM pg_temp.eq('aO', pg_temp.use('g'), '');
 PERFORM pg_temp.f('n', pg_temp.use('g'), 'permission denied');
 PERFORM pg_temp.f('s', pg_temp.use('g'), 'permission denied'); PERFORM pg_temp.f('sE', pg_temp.use('g'), 'permission denied');
 PERFORM pg_temp.f('pA', pg_temp.use('g'), 'only by the staff member it was issued to'); PERFORM pg_temp.f('p', pg_temp.use('g'), 'only by the staff member it was issued to');
 PERFORM pg_temp.eq('s', $q$select (used_at is null)::text from public.careers_download_grants where id='{g}'$q$, 'true');
 PERFORM pg_temp.eq('s', $q$select count(*) from public.careers_application_events where application_id='{a}' and event_type='cv_download_started'$q$, '0');
 PERFORM pg_temp.eq('aE', pg_temp.use('g'), '{g}');
$t$);
SELECT pg_temp.test('38', $t$
 PERFORM pg_temp.rel('a', 43); PERFORM pg_temp.sv('g', 's', pg_temp.gq('a_d','a','A','e','5 milliseconds')); PERFORM pg_sleep(0.05);
 PERFORM pg_temp.f('aA', pg_temp.use('g'), 'has expired');
 PERFORM pg_temp.eq('s', $q$select (used_at is null)::text from public.careers_download_grants where id='{g}'$q$, 'true');
$t$);
SELECT pg_temp.test('39', $t$
 PERFORM pg_temp.ne('20 parallel uses of one grant NOT EXECUTED: a rolled-back transaction is one session and its rows are invisible to other sessions; single-session reuse is refused in test 29');
$t$);
SELECT pg_temp.test('40', $t$
 DECLARE e record; t text; BEGIN
 FOR e IN SELECT * FROM (VALUES ('careers_privacy_notices','SELECT'),('careers_retention_settings','SELECT'),('careers_data_requests','SELECT'),('careers_application_events','SELECT'),
  ('careers_candidates','INSERT,SELECT,UPDATE'),('careers_applications','INSERT,SELECT,UPDATE'),('careers_application_documents','INSERT,SELECT,UPDATE'),('careers_email_outbox','INSERT,SELECT,UPDATE'),
  ('careers_consents','INSERT,SELECT'),('careers_erasure_log','INSERT,SELECT'),('careers_download_grants','INSERT,SELECT'),('careers_application_notes','SELECT'),
  ('careers_apply_limits','DELETE,INSERT,SELECT,UPDATE'),('careers_upload_intents','DELETE,INSERT,SELECT,UPDATE'),('careers_job_runs','DELETE,INSERT,SELECT,UPDATE')) v(t, p) LOOP
  PERFORM pg_temp.eq('p', format($q$select coalesce(string_agg(privilege_type, ',' order by privilege_type),'') from information_schema.role_table_grants where table_schema='public' and table_name='%s' and grantee='service_role'$q$, e.t), e.p);
  PERFORM pg_temp.f('s', 'truncate public.'||e.t, 'permission denied'); PERFORM pg_temp.f('s', 'truncate public.'||e.t||' cascade', 'permission denied');
  PERFORM pg_temp.f('aA', 'truncate public.'||e.t, 'permission denied'); PERFORM pg_temp.f('n', 'truncate public.'||e.t, 'permission denied');
 END LOOP;
 PERFORM pg_temp.eq('p', $q$select string_agg(table_name||'.'||column_name||':'||privilege_type, ',' order by 1) from information_schema.column_privileges where table_schema='public' and grantee='service_role' and table_name='careers_application_notes' and privilege_type<>'SELECT'$q$, 'careers_application_notes.body:UPDATE');
 FOREACH t IN ARRAY ARRAY['careers_application_events','careers_consents','careers_privacy_notices','careers_erasure_log','careers_application_notes'] LOOP PERFORM pg_temp.f('p', 'truncate public.'||t||' cascade', 'append-only'); END LOOP; END;
 PERFORM pg_temp.app('a');
 PERFORM pg_temp.f('s', $q$insert into public.careers_application_events(application_id,event_type) values('{a}','forged')$q$, 'permission denied');
 PERFORM pg_temp.f('s', $q$update public.careers_application_events set detail='{}'$q$, 'permission denied');
 PERFORM pg_temp.f('s', 'delete from public.careers_application_events', 'permission denied');
 PERFORM pg_temp.f('s', $q$delete from public.careers_applications where id='{a}'$q$, 'permission denied');
 PERFORM pg_temp.f('s', 'delete from public.careers_candidates', 'permission denied');
 PERFORM pg_temp.f('s', 'delete from public.careers_application_documents', 'permission denied');
 PERFORM pg_temp.f('s', $q$update public.careers_data_requests set status='completed'$q$, 'permission denied');
 PERFORM pg_temp.f('s', 'update public.careers_retention_settings set recruitment_months=1', 'permission denied');
 PERFORM pg_temp.f('s', 'delete from public.careers_erasure_log', 'permission denied');
 PERFORM pg_temp.f('s', $q$update public.careers_erasure_log set reason='manual'$q$, 'permission denied');
$t$);
SELECT pg_temp.test('41', $t$
 PERFORM pg_temp.cand('ex', 'multi@example.invalid');
 PERFORM pg_temp.sv('a', 's', $q$insert into public.careers_applications(job_id,matched_candidate_id,match_status,submitted_first_name,submitted_email) values('{jo}','{ex}','suggested','Ana','multi@example.invalid') returning id$q$);
 PERFORM pg_temp.x('aA', $q$update public.careers_applications set candidate_id='{ex}', match_status='confirmed', status='in_review' where id='{a}'$q$);
 PERFORM pg_temp.eq('s', $q${EV} application_id='{a}' and event_type<>'submitted'$q$, 'match_confirmed,status_changed');
 PERFORM pg_temp.x('s', $q$update public.careers_applications set status='withdrawn', anonymized_at=now(), submitted_first_name=null, submitted_email=null where id='{a}'$q$);
 PERFORM pg_temp.eq('s', $q${EV} application_id='{a}' and event_type<>'submitted'$q$, 'anonymized,match_confirmed,status_changed,status_changed');
 PERFORM pg_temp.app('b'); PERFORM pg_temp.doc('d', 'b', 50);
 PERFORM pg_temp.x('s', $q${U}inspection_status='passed', inspection_engine='pdf-structure-v1', scan_status='clean', scan_engine='clamav', {REL} where id='{d}'$q$);
 PERFORM pg_temp.eq('s', $q${EV} application_id='{b}' and event_type like 'document_%'$q$, 'document_inspection_passed,document_received,document_released,document_scan_clean');
 PERFORM pg_temp.app('k'); PERFORM pg_temp.doc('d3', 'k', 51);
 PERFORM pg_temp.x('s', $q${U}inspection_status='rejected', inspection_engine='pdf-structure-v1', deleted_at=now() where id='{d3}'$q$);
 PERFORM pg_temp.eq('s', $q${EV} application_id='{k}' and event_type like 'document_%'$q$, 'document_deleted,document_inspection_rejected,document_received');
 PERFORM pg_temp.eq('s', $q$select detail->>'engine' from public.careers_application_events where application_id='{k}' and event_type='document_inspection_rejected'$q$, 'pdf-structure-v1');
 PERFORM pg_temp.cand('gone', 'gone@example.invalid'); PERFORM pg_temp.cand('tg', 'target@example.invalid');
 PERFORM pg_temp.x('s', $q$update public.careers_candidates set anonymized_at=now(), merged_into='{tg}', first_name=null, last_name=null, email=null, phone=null where id='{gone}'$q$);
 PERFORM pg_temp.eq('s', $q${EV} candidate_id='{gone}' and event_type<>'candidate_created'$q$, 'candidate_anonymized,candidate_merged,candidate_updated');
 PERFORM pg_temp.eq('s', $q$select (lower(string_agg(detail::text, ' ')) ~ 'example\.invalid|ana|ficticia|0000-0000')::text from public.careers_application_events where candidate_id='{gone}' or application_id in ('{a}','{b}','{k}')$q$, 'false');
$t$);
SELECT pg_temp.test('42', $t$
 DECLARE r text; red text := $q$update public.careers_application_notes set body='%s' where id='{n}'$q$; BEGIN PERFORM pg_temp.app('a');
 PERFORM pg_temp.sv('n', 'aE', $q$insert into public.careers_application_notes(application_id,body) values('{a}','Fictional private remark about Ana') returning id$q$);
 PERFORM pg_temp.f('s', format(red, '[redacted]'), 'append-only'); PERFORM pg_temp.f('s', format(red, 'rewritten by the backend'), 'append-only');
 PERFORM pg_temp.x('s', $q$update public.careers_applications set anonymized_at=now(), submitted_first_name=null, submitted_last_name=null, submitted_email=null where id='{a}'$q$);
 PERFORM pg_temp.f('s', format(red, '[redacted]'), 'append-only');
 PERFORM pg_temp.x('s', $q$insert into public.careers_erasure_log(application_id,scope,reason) values('{a}','documents_deleted','retention')$q$);
 PERFORM pg_temp.f('s', format(red, '[redacted]'), 'append-only');
 PERFORM pg_temp.x('s', $q$insert into public.careers_erasure_log(application_id,scope,reason) values('{a}','full','data_request')$q$);
 PERFORM pg_temp.f('s', format(red, 'rewritten by the backend'), 'append-only'); PERFORM pg_temp.f('s', format(red, ''), 'append-only');
 FOREACH r IN ARRAY ARRAY['aA','aE'] LOOP PERFORM pg_temp.f(r, format(red, '[redacted]'), 'permission denied'); END LOOP;
 PERFORM pg_temp.f('p', format(red, '[redacted]'), 'append-only');
 PERFORM pg_temp.f('s', $q$update public.careers_application_notes set body='[redacted]', author_user_id='{A}' where id='{n}'$q$, 'permission denied');
 PERFORM pg_temp.x('s', format(red, '[redacted]'));
 PERFORM pg_temp.eq('s', $q$select body||'|'||author_user_id from public.careers_application_notes where id='{n}'$q$, '[redacted]|{E}');
 PERFORM pg_temp.f('s', format(red, '[redacted]'), 'append-only'); END;
 PERFORM pg_temp.eq('s', $q${EV} application_id='{a}' and event_type like 'note_%'$q$, 'note_added,note_redacted');
 PERFORM pg_temp.eq('s', $q$select (lower(string_agg(detail::text, ' ')) like '%remark%')::text from public.careers_application_events where application_id='{a}'$q$, 'false');
 PERFORM pg_temp.app('b');
 PERFORM pg_temp.sv('n2', 'aA', $q$insert into public.careers_application_notes(application_id,body) values('{b}','Another fictional note') returning id$q$);
 PERFORM pg_temp.f('s', $q$update public.careers_application_notes set body='[redacted]' where id='{n2}'$q$, 'append-only');
$t$);
-- ===== EXISTING CAREERS FUNCTIONALITY WITH MIGRATION A IN PLACE (the 12 earlier tests, E01-E12) =====
SELECT pg_temp.test('E01', $t$
 DECLARE t text; BEGIN FOREACH t IN ARRAY ARRAY['careers_clients','careers_jobs','careers_admin_users','careers_job_events','careers_public_positions'] LOOP PERFORM pg_temp.f('n', 'select * from public.'||t, 'permission denied'); END LOOP; END;
$t$);
SELECT pg_temp.test('E02', $t$
 PERFORM pg_temp.f('n', $q$insert into public.careers_jobs(slug,title) values('rehearsal-bad','Bad')$q$, 'permission denied');
 PERFORM pg_temp.f('n', $q$update public.careers_jobs set title='Bad'$q$, 'permission denied'); PERFORM pg_temp.f('n', 'delete from public.careers_jobs', 'permission denied');
$t$);
SELECT pg_temp.test('E03', $t$
 DECLARE t text; BEGIN FOREACH t IN ARRAY ARRAY['careers_clients','careers_jobs','careers_admin_users','careers_job_events'] LOOP PERFORM pg_temp.eq('aO', 'select count(*) from public.'||t, '0'); END LOOP; END;
 PERFORM pg_temp.f('aO', $q$insert into public.careers_jobs(slug,title) values('rehearsal-outsider','Bad')$q$, 'Authorized Careers role required');
$t$);
SELECT pg_temp.test('E04', $t$
 DECLARE cv text[]; BEGIN
 PERFORM pg_temp.x('aE', $q$insert into public.careers_jobs(slug,title) values('rehearsal-editor-draft','Draft')$q$);
 PERFORM pg_temp.x('aE', $q$update public.careers_jobs set summary='Draft content' where slug='rehearsal-editor-draft'$q$);
 FOREACH cv SLICE 1 IN ARRAY ARRAY[['client_visibility',$q$'named'$q$],['client_publication_approved','true'],['public_company_name',$q$'Name'$q$],['public_company_website',$q$'https://example.com'$q$],
  ['public_company_logo_url',$q$'https://example.com/logo.png'$q$],['salary_visibility','true'],['client_id',$q$'{CL}'$q$],['status',$q$'active'$q$]] LOOP
  PERFORM pg_temp.f('aE', format($q$update public.careers_jobs set %s=%s where slug='rehearsal-editor-draft'$q$, cv[1], cv[2]), ''); END LOOP; END;
 PERFORM pg_temp.f('aE', $q$update public.careers_admin_users set role='admin'$q$, 'permission denied');
 PERFORM pg_temp.f('aE', $q$insert into public.careers_admin_users(user_id,role) values('{O}','admin')$q$, 'permission denied');
$t$);
SELECT pg_temp.test('E05', $t$
 DECLARE r text; BEGIN FOREACH r IN ARRAY ARRAY['aA','aE'] LOOP
  PERFORM pg_temp.f(r, $q$update public.careers_job_events set event_type='forged'$q$, 'permission denied'); PERFORM pg_temp.f(r, 'delete from public.careers_job_events', 'permission denied');
  PERFORM pg_temp.f(r, $q$insert into public.careers_job_events(job_id,event_type) values(gen_random_uuid(),'forged')$q$, 'permission denied'); PERFORM pg_temp.f(r, 'truncate public.careers_job_events', 'permission denied'); END LOOP; END;
$t$);
SELECT pg_temp.test('E06', $t$
 PERFORM pg_temp.mj('redaction');
 PERFORM pg_temp.eq('n', $q$select public.careers_public_jobs('rehearsal-redaction')$q$, '[]');
 PERFORM pg_temp.x('aA', $q$update public.careers_jobs set status='active' where slug='rehearsal-redaction'$q$);
 PERFORM pg_temp.eq('n', $q$select (p->>'slug' = 'rehearsal-redaction' and coalesce(p->>'public_company_name', p->>'public_company_website', p->>'public_company_logo_url', p->>'salary_min', p->>'salary_max', p->>'salary_currency', p->>'salary_period', p->>'salary_notes') is null
  and not p ?| array['client_id','id','internal_notes','created_by','updated_by'] and p::text !~ 'Secret Client|secret\.example|Hidden note')::text from (select public.careers_public_jobs('rehearsal-redaction')->0 as p) q$q$, 'true');
$t$);
SELECT pg_temp.test('E07', $t$
 DECLARE cv text[]; BEGIN PERFORM pg_temp.mj('leak-check');
 FOREACH cv SLICE 1 IN ARRAY ARRAY[['industry','Secret Client'],['remote_eligibility','https://secret.example'],['application_instructions','Private note'],['summary','{CL}']] LOOP
  PERFORM pg_temp.f('aA', format($q$update public.careers_jobs set %s='%s',status='active' where slug='rehearsal-leak-check'$q$, cv[1], cv[2]), 'Private client information found'); END LOOP; END;
$t$);
SELECT pg_temp.test('E08', $t$
 DECLARE s text; BEGIN PERFORM pg_temp.mj('salary');
 FOREACH s IN ARRAY ARRAY['salary_min=null','salary_max=null','salary_min=-1','salary_max=99',$q$salary_min='NaN'$q$,$q$salary_max='Infinity'$q$,'salary_currency=null',$q$salary_period='INVALID'$q$,'salary_min=null,salary_max=null,salary_visibility=true'] LOOP
  PERFORM pg_temp.f('aA', 'update public.careers_jobs set '||s||$q$ where slug='rehearsal-salary'$q$, 'alary'); END LOOP; END;
 PERFORM pg_temp.x('aA', $q$update public.careers_jobs set salary_max=salary_min where slug='rehearsal-salary'$q$);
 PERFORM pg_temp.x('aA', $q$update public.careers_jobs set salary_min=null,salary_max=null where slug='rehearsal-salary'$q$);
$t$);
SELECT pg_temp.test('E09', $t$
 PERFORM pg_temp.mj('named');
 PERFORM pg_temp.x('aA', $q$update public.careers_jobs set client_visibility='named' where slug='rehearsal-named'$q$);
 PERFORM pg_temp.f('aA', $q$update public.careers_jobs set status='active' where slug='rehearsal-named'$q$, 'Named clients require separate Admin publication approval');
 PERFORM pg_temp.x('aA', $q$update public.careers_jobs set client_publication_approved=true,status='active' where slug='rehearsal-named'$q$);
 PERFORM pg_temp.eq('n', $q$select (public.careers_public_jobs('rehearsal-named')::text like '%Secret Client%')::text$q$, 'true');
 PERFORM pg_temp.f('aA', $q$update public.careers_jobs set public_company_name='Changed' where slug='rehearsal-named'$q$, 'Named clients require separate Admin publication approval');
 PERFORM pg_temp.x('aA', $q$update public.careers_jobs set status='on_hold',public_company_name='Changed' where slug='rehearsal-named'$q$);
 PERFORM pg_temp.eq('aA', $q$select client_publication_approved::text from public.careers_jobs where slug='rehearsal-named'$q$, 'false');
$t$);
SELECT pg_temp.test('E10', $t$
 DECLARE s text; BEGIN PERFORM pg_temp.mj('lifecycle');
 PERFORM pg_temp.eq('aA', $q$select (published_at is null)::text from public.careers_jobs where slug='rehearsal-lifecycle'$q$, 'true');
 PERFORM pg_temp.x('aA', $q$update public.careers_jobs set status='active' where slug='rehearsal-lifecycle'$q$);
 PERFORM pg_temp.sv('first', 'aA', $q$select published_at from public.careers_jobs where slug='rehearsal-lifecycle'$q$);
 PERFORM pg_temp.x('aA', $q$update public.careers_jobs set published_at=now()-interval '1 year' where slug='rehearsal-lifecycle'$q$);
 PERFORM pg_temp.eq('aA', $q$select published_at from public.careers_jobs where slug='rehearsal-lifecycle'$q$, '{first}');
 FOREACH s IN ARRAY ARRAY['on_hold','active','closed','active','archived'] LOOP
  PERFORM pg_temp.x('aA', format($q$update public.careers_jobs set status='%s' where slug='rehearsal-lifecycle'$q$, s));
  PERFORM pg_temp.eq('aA', $q$select published_at from public.careers_jobs where slug='rehearsal-lifecycle'$q$, '{first}');
  PERFORM pg_temp.eq('n', $q$select jsonb_array_length(public.careers_public_jobs('rehearsal-lifecycle'))$q$, CASE WHEN s = 'active' THEN '1' ELSE '0' END); END LOOP; END;
 PERFORM pg_temp.eq('aA', $q$select string_agg(event_type, ',' order by event_type) from public.careers_job_events where job_id=(select id from public.careers_jobs where slug='rehearsal-lifecycle')$q$, 'archived,closed,created,paused,published,reactivated,reactivated,updated');
 PERFORM pg_temp.f('aA', $q$update public.careers_jobs set slug='rehearsal-new-lifecycle' where slug='rehearsal-lifecycle'$q$, 'permanent');
$t$);
SELECT pg_temp.test('E11', $t$
 PERFORM pg_temp.mj('expiry');
 PERFORM pg_temp.f('aA', $q$update public.careers_jobs set status='active',expires_at=now()-interval '1 second' where slug='rehearsal-expiry'$q$, 'Expiration must be in the future');
 PERFORM pg_temp.x('aA', $q$update public.careers_jobs set status='active',expires_at=now()+interval '1 hour' where slug='rehearsal-expiry'$q$);
 PERFORM pg_temp.eq('n', $q$select jsonb_array_length(public.careers_public_jobs('rehearsal-expiry'))$q$, '1');
 PERFORM pg_temp.x('p', $q$update public.careers_public_positions set expires_at=now()-interval '1 second' where slug='rehearsal-expiry'$q$);
 PERFORM pg_temp.eq('n', $q$select public.careers_public_jobs('rehearsal-expiry')$q$, '[]');
$t$);
SELECT pg_temp.test('E12', $t$
 DECLARE t text; BEGIN
 PERFORM pg_temp.eq('p', $q$select string_agg(p.proname||':'||r.rolname,',' order by p.proname) from pg_proc p join pg_roles r on r.oid=p.proowner where p.prosecdef and p.pronamespace='public'::regnamespace and p.proname<>'careers_app_audit'$q$,
  'careers_public_jobs:sync_careers_public_reader,careers_role:sync_careers_role_reader,careers_sync_public_and_audit:sync_careers_audit_writer');
 PERFORM pg_temp.eq('p', $q$select count(*) from pg_roles where rolname like 'sync_careers_%' and (rolcanlogin or rolbypassrls or rolsuper or rolcreaterole or rolcreatedb)$q$, '0');
 PERFORM pg_temp.eq('p', $q$select count(*) from pg_proc where prosecdef and pronamespace='public'::regnamespace and proconfig is distinct from ARRAY['search_path=pg_catalog']$q$, '0');
 FOREACH t IN ARRAY ARRAY['careers_jobs','careers_clients','careers_job_events'] LOOP PERFORM pg_temp.eq('p', format($q$select has_table_privilege('sync_careers_public_reader','public.%s','SELECT')::text$q$, t), 'false'); END LOOP; END;
 PERFORM pg_temp.eq('n', 'select (jsonb_array_length(public.careers_public_jobs())<=100)::text', 'true');
$t$);
-- ===== HOSTED-SPECIFIC CHECKS (effective and inherited privileges, ownership, existing objects) =====
SELECT pg_temp.test('X1', $t$
 PERFORM pg_temp.eq('p', $q$select string_agg(distinct coalesce(r.rolname,'PUBLIC'), ',' order by coalesce(r.rolname,'PUBLIC')) from pg_class c cross join lateral aclexplode(c.relacl) a left join pg_roles r on r.oid=a.grantee where c.relnamespace='public'::regnamespace and c.relname = any(pg_temp.nt())$q$,
  'authenticated,'||current_user||',service_role,sync_careers_app_audit_writer');
 PERFORM pg_temp.eq('p', $q$select count(*) from pg_class c where c.relnamespace='public'::regnamespace and c.relname = any(pg_temp.nt()) and pg_get_userbyid(c.relowner) <> current_user$q$, '0');
 PERFORM pg_temp.eq('p', $q$select count(*) from pg_attribute a join pg_class c on c.oid=a.attrelid cross join lateral aclexplode(a.attacl) x left join pg_roles r on r.oid=x.grantee where c.relnamespace='public'::regnamespace and c.relname = any(pg_temp.nt()) and coalesce(r.rolname,'PUBLIC') not in ('authenticated','service_role')$q$, '0');
$t$);
SELECT pg_temp.test('X2', $t$
 DECLARE r text; BEGIN FOR r IN SELECT rolname FROM pg_roles WHERE rolname IN ('anon','authenticator','sync_careers_role_reader','sync_careers_public_reader','sync_careers_audit_writer') LOOP
  PERFORM pg_temp.c((SELECT count(*) FROM pg_class c WHERE c.relnamespace='public'::regnamespace AND c.relname = any(pg_temp.nt()) AND (has_table_privilege(r, c.oid, 'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER') OR has_any_column_privilege(r, c.oid, 'SELECT,INSERT,UPDATE,REFERENCES'))) = 0, 'role '||r||' holds an effective privilege on a candidate table');
 END LOOP; END;
 PERFORM pg_temp.info('roles with effective privileges, inheritance included: '||(SELECT string_agg(rolname, ',' ORDER BY rolname) FROM pg_roles r WHERE EXISTS (SELECT 1 FROM pg_class c WHERE c.relnamespace='public'::regnamespace AND c.relname = any(pg_temp.nt()) AND has_table_privilege(r.rolname, c.oid, 'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER'))));
$t$);
SELECT pg_temp.test('X3', $t$
 PERFORM pg_temp.eq('p', $q$select count(*) from pg_auth_members m where (m.roleid = 'sync_careers_app_audit_writer'::regrole and (m.set_option or m.inherit_option)) or m.member = 'sync_careers_app_audit_writer'::regrole$q$, '0');
 PERFORM pg_temp.info('audit writer role memberships left: '||(SELECT coalesce(string_agg(m.member::regrole||' admin='||m.admin_option||' inherit='||m.inherit_option||' set='||m.set_option, ','), 'none') FROM pg_auth_members m WHERE m.roleid = 'sync_careers_app_audit_writer'::regrole));
 PERFORM pg_temp.eq('p', $q$select string_agg(p.proname, ',' order by p.proname) from pg_proc p where p.pronamespace='public'::regnamespace and pg_get_userbyid(p.proowner)='sync_careers_app_audit_writer'$q$, 'careers_app_audit');
 PERFORM pg_temp.eq('p', $q$select count(*) from pg_class c where pg_get_userbyid(c.relowner)='sync_careers_app_audit_writer'$q$, '0');
 PERFORM pg_temp.eq('p', $q$select string_agg(distinct coalesce(r.rolname,'PUBLIC'), ',' order by coalesce(r.rolname,'PUBLIC')) from pg_proc p cross join lateral aclexplode(p.proacl) a left join pg_roles r on r.oid=a.grantee where p.pronamespace='public'::regnamespace and p.proname in ('careers_apply_limit_hit','careers_apply_limits_purge','careers_job_start','careers_job_finish')$q$, current_user||',service_role');
 PERFORM pg_temp.info('members of authenticated/service_role/anon: '||(SELECT string_agg(m.member::regrole||'>'||m.roleid::regrole||CASE WHEN m.inherit_option THEN '(inherits)' ELSE '' END, ',' ORDER BY 1) FROM pg_auth_members m WHERE m.roleid::regrole::text IN ('anon','authenticated','service_role')));
$t$);
SELECT pg_temp.test('X4', $t$
 PERFORM pg_temp.c(pg_temp.sub('{fp0}') = pg_temp.sub('{fpre}'), 'existing objects at the start of the transaction differ from the pre-rehearsal read-only fingerprint: '||pg_temp.sub('{fp0}'));
 PERFORM pg_temp.c(pg_temp.fp0() = pg_temp.sub('{fp0}'), 'existing Careers objects changed: '||pg_temp.fp0()||' vs '||pg_temp.sub('{fp0}'));
 PERFORM pg_temp.info('existing-object fingerprint: pre-rehearsal '||pg_temp.sub('{fpre}')||', at start '||pg_temp.sub('{fp0}')||' after '||pg_temp.fp0());
 PERFORM pg_temp.info('new-object fingerprint (15 tables, 13 functions: columns, constraints, indexes, policies, triggers, owners, grants, function bodies) '||pg_temp.fp(pg_temp.nt(), ARRAY['careers_actor','careers_validate_application','careers_validate_candidate','careers_stamp_staff_row','careers_block_change','careers_guard_note','careers_guard_document','careers_guard_download_grant','careers_app_audit','careers_apply_limit_hit','careers_apply_limits_purge','careers_job_start','careers_job_finish'], false));
 PERFORM pg_temp.info('schema public ACL entries added: '||(SELECT coalesce(string_agg(a, ','), 'none') FROM (SELECT unnest(nspacl)::text AS a FROM pg_namespace WHERE nspname='public' EXCEPT SELECT unnest(pg_temp.sub('{nsacl0}')::text[])) q));
 PERFORM pg_temp.info('ran as '||current_user||' (session '||session_user||', superuser '||(SELECT rolsuper FROM pg_roles WHERE rolname=current_user)||'), PostgreSQL '||current_setting('server_version'));
$t$);
-- ===== RESULT: always raises, so nothing above can be committed =====
DO $$ DECLARE s text; d text; n text; BEGIN
 SELECT string_agg(t||':'||st||k, ' ' ORDER BY ord), string_agg(CASE WHEN st IN ('F','N','P*') THEN t||'['||nt||']' END, ' ; ' ORDER BY ord)
  INTO s, d FROM (SELECT t, min(i) AS ord, count(*) FILTER (WHERE ok) AS k,
   CASE WHEN bool_or(ok IS FALSE) THEN 'F' WHEN bool_or(ok) AND bool_or(ok IS NULL) THEN 'P*' WHEN bool_or(ok) THEN 'P' ELSE 'N' END AS st,
   string_agg(note, ' / ' ORDER BY i) FILTER (WHERE ok IS NOT TRUE) AS nt FROM res WHERE t NOT LIKE 'info%' GROUP BY t) q;
 SELECT string_agg(note, ' ; ' ORDER BY i) INTO n FROM res WHERE t LIKE 'info%';
 RAISE EXCEPTION 'REHEARSAL_RESULT % ## % ## INFO %', s, coalesce(d,'no failures'), coalesce(n,'');
END $$;
ROLLBACK;
