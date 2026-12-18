-- PROPOSAL ONLY: Migration C, revision 3 (application security hardening). NOT EXECUTED ON THE HOSTED DATABASE.
-- Submit through the Supabase migration tool only after explicit approval. One transaction; any failure undoes everything.
-- Adds: 4 columns, 2 constraints, 1 restricted NOLOGIN role, 5 functions, 1 trigger, 4 policies, 2 backend column permissions.
-- Replaces the body of 6 existing functions (owners, permissions, signatures and triggers untouched).
-- Removes: one staff column permission and one staff policy (direct use of a download grant).
-- No table, index, bucket, schedule or extension is created; no existing row is changed; native applications stay off.
-- Revision 2 (independent review C-R01 to C-R06): passages marked "R2". Revision 3 (C-R07, C-R08): passages marked "R3".
BEGIN;
SET LOCAL lock_timeout = '5s';

-- 0. State before, kept only for the end-state assertions below.
CREATE TEMP TABLE careers_c_before ON COMMIT DROP AS
 SELECT p.proname AS name, p.proowner AS owner, coalesce(p.proacl::text,'') AS acl, p.prosecdef AS secdef, coalesce(p.proconfig::text,'') AS config
 FROM pg_catalog.pg_proc AS p WHERE p.pronamespace = 'public'::regnamespace AND p.proname IN
  ('careers_validate_application','careers_validate_candidate','careers_stamp_staff_row','careers_guard_document','careers_guard_download_grant','careers_block_change')
 UNION ALL SELECT 'rows', 0, concat_ws(',', (SELECT count(*) FROM public.careers_jobs), (SELECT count(*) FROM public.careers_applications),
  (SELECT count(*) FROM public.careers_candidates), (SELECT count(*) FROM public.careers_application_documents), (SELECT count(*) FROM public.careers_download_grants)), false, '';

-- 1. Submission attempts: the browser proves it owns an attempt with a random token (only its hash is stored), and the
--    submitted details are bound to the attempt so that a retry returns the same result and a different payload is refused.
ALTER TABLE public.careers_upload_intents ADD COLUMN token_sha256 text CHECK (token_sha256 ~ '^[0-9a-f]{64}$');
ALTER TABLE public.careers_upload_intents ADD COLUMN payload_sha256 text CHECK (payload_sha256 ~ '^[0-9a-f]{64}$');

-- 2. Each security result names the checksum of the bytes that were actually examined. A result for other bytes cannot be
--    stored, and a release therefore always refers to two results for exactly this file.
ALTER TABLE public.careers_application_documents ADD COLUMN inspection_sha256 text;
ALTER TABLE public.careers_application_documents ADD COLUMN scan_sha256 text;
ALTER TABLE public.careers_application_documents ADD CONSTRAINT careers_documents_inspection_checksum_check
 CHECK (inspection_status = 'pending' OR inspection_sha256 IS NOT DISTINCT FROM sha256);
ALTER TABLE public.careers_application_documents ADD CONSTRAINT careers_documents_scan_checksum_check
 CHECK (scan_status NOT IN ('clean','infected') OR scan_sha256 IS NOT DISTINCT FROM sha256);

-- 3. Application rules. Identical to the installed function except for the passages marked "Migration C".
CREATE OR REPLACE FUNCTION public.careers_validate_application() RETURNS trigger LANGUAGE plpgsql SET search_path = pg_catalog AS $$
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
  -- Migration B: and only vacancies set to the native method, and only while native applications are switched on.
  -- Migration C (R2): expiry is judged at the real current time, not at the time the transaction began.
  IF NEW.source = 'web_form' AND NOT EXISTS (SELECT 1 FROM public.careers_jobs AS j WHERE j.id = NEW.job_id AND j.status = 'active' AND (j.expires_at IS NULL OR j.expires_at > clock_timestamp())
     AND j.application_method = 'native' AND public.careers_native_applications_enabled()) THEN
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
  -- Migration C: anonymization is one-way and complete, for every caller including the backend.
  IF OLD.anonymized_at IS NOT NULL THEN
   IF NEW.anonymized_at IS DISTINCT FROM OLD.anonymized_at
      OR coalesce(NEW.submitted_first_name, NEW.submitted_last_name, NEW.submitted_email, NEW.submitted_phone, NEW.submitted_location,
                  NEW.submitted_position, NEW.submitted_linkedin_url, NEW.comments) IS NOT NULL
      OR (NEW.candidate_id IS DISTINCT FROM OLD.candidate_id AND NEW.candidate_id IS NOT NULL)
      OR (NEW.matched_candidate_id IS DISTINCT FROM OLD.matched_candidate_id AND NEW.matched_candidate_id IS NOT NULL)
      OR (NEW.repeat_of IS DISTINCT FROM OLD.repeat_of AND NEW.repeat_of IS NOT NULL) THEN
    RAISE EXCEPTION 'An anonymized application cannot regain personal information or links';
   END IF;
  ELSIF NEW.anonymized_at IS NOT NULL THEN
   IF current_user <> 'service_role' THEN RAISE EXCEPTION 'Applications are anonymized by the erasure service only'; END IF;
   -- R2: the erasure is recorded for this application itself, its files are deleted first, and no link to a person,
   -- a suggested person or an earlier application survives. An undecided suggestion lapses.
   IF NOT EXISTS (SELECT 1 FROM public.careers_erasure_log AS e WHERE e.scope IN ('anonymized','full') AND e.application_id = OLD.id) THEN
    RAISE EXCEPTION 'Anonymization requires a recorded erasure';
   END IF;
   IF EXISTS (SELECT 1 FROM public.careers_application_documents AS d WHERE d.application_id = OLD.id AND d.deleted_at IS NULL) THEN
    RAISE EXCEPTION 'An application is anonymized only after its documents are deleted';
   END IF;
   NEW.candidate_id = NULL; NEW.matched_candidate_id = NULL; NEW.repeat_of = NULL;
   IF NEW.match_status = 'suggested' THEN NEW.match_status = 'rejected'; END IF;
   NEW.anonymized_at = now(); NEW.submitted_first_name = NULL; NEW.submitted_last_name = NULL; NEW.submitted_email = NULL; NEW.submitted_email_normalized = NULL;
   NEW.submitted_phone = NULL; NEW.submitted_location = NULL; NEW.submitted_position = NULL; NEW.submitted_linkedin_url = NULL; NEW.comments = NULL;
  END IF;
  IF NEW.status IS DISTINCT FROM OLD.status THEN NEW.status_changed_at = now(); END IF;
 END IF;
 -- Migration C: an application is never linked to an anonymized or merged candidate.
 -- R2: the candidate rows are locked first, so a link waits for an erasure or merge in progress and then sees its result.
 IF (TG_OP = 'INSERT' OR NEW.candidate_id IS DISTINCT FROM OLD.candidate_id OR NEW.matched_candidate_id IS DISTINCT FROM OLD.matched_candidate_id)
    AND (NEW.candidate_id IS NOT NULL OR NEW.matched_candidate_id IS NOT NULL) THEN
  PERFORM 1 FROM public.careers_candidates AS c WHERE c.id IN (NEW.candidate_id, NEW.matched_candidate_id) ORDER BY c.id FOR SHARE;
 END IF;
 IF EXISTS (SELECT 1 FROM public.careers_candidates AS c WHERE (c.anonymized_at IS NOT NULL OR c.merged_into IS NOT NULL)
            AND ((c.id = NEW.candidate_id AND (TG_OP = 'INSERT' OR NEW.candidate_id IS DISTINCT FROM OLD.candidate_id))
              OR (c.id = NEW.matched_candidate_id AND (TG_OP = 'INSERT' OR NEW.matched_candidate_id IS DISTINCT FROM OLD.matched_candidate_id)))) THEN
  RAISE EXCEPTION 'An application cannot be linked to an anonymized or merged candidate';
 END IF;
 -- R2: nor does it point to an earlier application that has been anonymized (waits for an erasure in progress).
 IF NEW.repeat_of IS NOT NULL AND (TG_OP = 'INSERT' OR NEW.repeat_of IS DISTINCT FROM OLD.repeat_of) THEN
  PERFORM 1 FROM public.careers_applications AS a WHERE a.id = NEW.repeat_of AND a.anonymized_at IS NULL FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION 'An application cannot refer to an anonymized application'; END IF;
 END IF;
 NEW.updated_at = now(); NEW.updated_by = public.careers_actor(); RETURN NEW;
END $$;

-- 4. Candidate rules. Identical to the installed function except for the passages marked "Migration C".
CREATE OR REPLACE FUNCTION public.careers_validate_candidate() RETURNS trigger LANGUAGE plpgsql SET search_path = pg_catalog AS $$
DECLARE actor_role text := public.careers_role(); target record;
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
  -- Migration C: anonymization is one-way and complete, for every caller including the backend.
  IF OLD.anonymized_at IS NOT NULL THEN
   IF NEW.anonymized_at IS DISTINCT FROM OLD.anonymized_at OR NEW.merged_into IS DISTINCT FROM OLD.merged_into OR NEW.talent_pool OR NEW.identity_verified IS DISTINCT FROM OLD.identity_verified
      OR coalesce(NEW.first_name, NEW.last_name, NEW.email, NEW.phone, NEW.current_location, NEW.current_position, NEW.linkedin_url, NEW.retention_exception_note) IS NOT NULL THEN
    RAISE EXCEPTION 'An anonymized candidate cannot regain personal information or links';
   END IF;
  ELSIF NEW.anonymized_at IS NOT NULL THEN
   IF current_user <> 'service_role' THEN RAISE EXCEPTION 'Candidates are anonymized by the erasure service only'; END IF;
   IF NOT EXISTS (SELECT 1 FROM public.careers_erasure_log AS e WHERE e.scope IN ('anonymized','full') AND e.candidate_id = OLD.id) THEN
    RAISE EXCEPTION 'Anonymization requires a recorded erasure';
   END IF;
   -- R2: a person is erased only after the applications and merged records that still describe them; suggestions that
   -- point here lapse; the free-text origin note and the merge link are emptied with the rest.
   IF EXISTS (SELECT 1 FROM public.careers_applications AS a WHERE a.candidate_id = OLD.id AND a.anonymized_at IS NULL)
      OR EXISTS (SELECT 1 FROM public.careers_candidates AS c WHERE c.merged_into = OLD.id AND c.anonymized_at IS NULL) THEN
    RAISE EXCEPTION 'A candidate is anonymized only after its applications and merged records';
   END IF;
   UPDATE public.careers_applications SET matched_candidate_id = NULL, match_status = CASE WHEN match_status = 'suggested' THEN 'rejected' ELSE match_status END
    WHERE matched_candidate_id = OLD.id;
   NEW.source_reference = NULL; NEW.merged_into = NULL;
   NEW.anonymized_at = now(); NEW.first_name = NULL; NEW.last_name = NULL; NEW.email = NULL; NEW.phone = NULL; NEW.current_location = NULL;
   NEW.current_position = NULL; NEW.linkedin_url = NULL; NEW.retention_exception_note = NULL; NEW.talent_pool = false;
  END IF;
  -- Migration C: merges stay flat, so a loop of any length is impossible. The target row is locked, so two opposite
  -- merges started at the same moment cannot both succeed.
  IF NEW.merged_into IS DISTINCT FROM OLD.merged_into AND NEW.merged_into IS NOT NULL THEN
   SELECT c.merged_into, c.anonymized_at INTO target FROM public.careers_candidates AS c WHERE c.id = NEW.merged_into FOR UPDATE;
   IF NOT FOUND OR target.merged_into IS NOT NULL OR target.anonymized_at IS NOT NULL THEN RAISE EXCEPTION 'A candidate can be merged only into an active, unmerged candidate'; END IF;
   IF EXISTS (SELECT 1 FROM public.careers_candidates AS c WHERE c.merged_into = OLD.id) THEN RAISE EXCEPTION 'A candidate that others were merged into cannot itself be merged'; END IF;
  END IF;
 END IF;
 NEW.email_normalized = nullif(lower(btrim(NEW.email)), '');
 NEW.phone_normalized = nullif(regexp_replace(coalesce(NEW.phone, ''), '[^0-9]', '', 'g'), '');
 NEW.updated_at = now(); NEW.updated_by = public.careers_actor(); RETURN NEW;
END $$;

-- 5. Staff-written rows. Identical to the installed function except for the two passages marked "Migration C".
CREATE OR REPLACE FUNCTION public.careers_stamp_staff_row() RETURNS trigger LANGUAGE plpgsql SET search_path = pg_catalog AS $$
BEGIN
 IF TG_TABLE_NAME = 'careers_application_notes' THEN
  IF current_user <> 'service_role' THEN NEW.id = gen_random_uuid(); NEW.author_user_id = public.careers_actor(); NEW.created_at = now(); END IF;
  -- Migration C: no note on an anonymized application. The row lock makes a note wait for an erasure in progress.
  PERFORM 1 FROM public.careers_applications AS a WHERE a.id = NEW.application_id FOR SHARE;
  IF EXISTS (SELECT 1 FROM public.careers_applications AS a WHERE a.id = NEW.application_id AND a.anonymized_at IS NOT NULL) THEN
   RAISE EXCEPTION 'Notes cannot be added to an anonymized application';
  END IF;
 ELSIF TG_TABLE_NAME = 'careers_consents' THEN
  IF current_user <> 'service_role' THEN NEW.id = gen_random_uuid(); NEW.recorded_by = public.careers_actor(); END IF;
  NEW.recorded_at = now();
  -- Migration C: an erased person cannot be given a consent again; only a withdrawal may still be recorded.
  -- R2: the rows are locked first, so a consent waits for an erasure in progress and then sees its result.
  -- R3: every consent row, a withdrawal included, takes these locks (candidate first, the order an erasure uses).
  PERFORM 1 FROM public.careers_candidates AS c WHERE c.id = NEW.candidate_id FOR SHARE;
  PERFORM 1 FROM public.careers_applications AS a WHERE a.id = NEW.application_id FOR SHARE;
  -- R3: a withdrawal can always be recorded, but it names a candidate next to an application only while that candidate
  -- is the person of that application. After an anonymization (or for any other candidate) the withdrawal is kept for
  -- the application alone, so it cannot bring back a link the erasure removed.
  IF NEW.action = 'withdrawn' AND NEW.candidate_id IS NOT NULL AND NEW.application_id IS NOT NULL
     AND NOT EXISTS (SELECT 1 FROM public.careers_applications AS a WHERE a.id = NEW.application_id AND a.anonymized_at IS NULL AND a.candidate_id = NEW.candidate_id) THEN
   NEW.candidate_id = NULL;
  END IF;
  IF NEW.action <> 'withdrawn' AND (EXISTS (SELECT 1 FROM public.careers_applications AS a WHERE a.id = NEW.application_id AND a.anonymized_at IS NOT NULL)
     OR EXISTS (SELECT 1 FROM public.careers_candidates AS c WHERE c.id = NEW.candidate_id AND c.anonymized_at IS NOT NULL)) THEN
   RAISE EXCEPTION 'Consent cannot be recorded for an anonymized record';
  END IF;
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

-- 6. Document rules. Identical to the installed function except for the passages marked "Migration C".
CREATE OR REPLACE FUNCTION public.careers_guard_document() RETURNS trigger LANGUAGE plpgsql SET search_path = pg_catalog AS $$
BEGIN
 IF TG_OP = 'INSERT' THEN
  IF NEW.bucket <> 'careers-cv-quarantine' OR NEW.inspection_status <> 'pending' OR NEW.scan_status <> 'pending'
     OR NEW.inspection_engine IS NOT NULL OR NEW.inspected_at IS NOT NULL OR NEW.scan_engine IS NOT NULL OR NEW.scanned_at IS NOT NULL
     OR NEW.released_at IS NOT NULL OR NEW.deleted_at IS NOT NULL OR NEW.scan_attempts <> 0
     OR NEW.backed_up_at IS NOT NULL OR NEW.backup_verified_at IS NOT NULL OR NEW.backup_removed_at IS NOT NULL
     OR NEW.inspection_sha256 IS NOT NULL OR NEW.scan_sha256 IS NOT NULL THEN   -- Migration C
   RAISE EXCEPTION 'A new document starts in quarantine with both checks pending';
  END IF;
  -- Migration C: no document for an anonymized application (waits for an erasure in progress).
  PERFORM 1 FROM public.careers_applications AS a WHERE a.id = NEW.application_id AND a.anonymized_at IS NULL FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION 'A document cannot be added to an anonymized application'; END IF;
  NEW.id = gen_random_uuid(); NEW.created_at = now(); RETURN NEW;
 END IF;
 IF NEW.id IS DISTINCT FROM OLD.id OR NEW.application_id IS DISTINCT FROM OLD.application_id OR NEW.storage_path IS DISTINCT FROM OLD.storage_path
    OR NEW.sha256 IS DISTINCT FROM OLD.sha256 OR NEW.size_bytes IS DISTINCT FROM OLD.size_bytes OR NEW.detected_type IS DISTINCT FROM OLD.detected_type
    OR NEW.kind IS DISTINCT FROM OLD.kind OR NEW.created_at IS DISTINCT FROM OLD.created_at THEN
  RAISE EXCEPTION 'Document identity is permanent';
 END IF;
 -- Migration C: the file name is part of the record; it can only be replaced by the redaction marker after an erasure.
 IF NEW.original_filename IS DISTINCT FROM OLD.original_filename AND NOT (NEW.original_filename = '[redacted]'
    AND EXISTS (SELECT 1 FROM public.careers_applications AS a WHERE a.id = OLD.application_id AND a.anonymized_at IS NOT NULL)) THEN
  RAISE EXCEPTION 'A document file name can only be redacted after anonymization';
 END IF;
 IF OLD.original_filename = '[redacted]' AND (NEW.released_at IS DISTINCT FROM OLD.released_at) THEN RAISE EXCEPTION 'A redacted document cannot be released'; END IF;
 -- Check 1: inspection. pending -> passed | rejected, then frozen.
 IF OLD.inspection_status <> 'pending' AND (NEW.inspection_status IS DISTINCT FROM OLD.inspection_status
    OR NEW.inspection_engine IS DISTINCT FROM OLD.inspection_engine OR NEW.inspected_at IS DISTINCT FROM OLD.inspected_at
    OR NEW.inspection_sha256 IS DISTINCT FROM OLD.inspection_sha256) THEN   -- Migration C: the checksum is part of the result
  RAISE EXCEPTION 'An inspection result is final';
 END IF;
 IF OLD.inspection_status = 'pending' AND NEW.inspection_status <> 'pending' THEN NEW.inspected_at = now(); END IF;
 -- Check 2: malware scan. pending -> clean | infected | failed; failed -> pending only; clean and infected frozen.
 IF NEW.scan_status IS DISTINCT FROM OLD.scan_status AND NOT (
      (OLD.scan_status = 'pending' AND NEW.scan_status IN ('clean','infected','failed'))
   OR (OLD.scan_status = 'failed' AND NEW.scan_status = 'pending')) THEN   -- a failed scan may only be queued again, never released
  RAISE EXCEPTION 'A scan verdict is final';
 END IF;
 IF OLD.scan_status IN ('clean','infected') AND (NEW.scan_engine IS DISTINCT FROM OLD.scan_engine OR NEW.scanned_at IS DISTINCT FROM OLD.scanned_at
    OR NEW.scan_sha256 IS DISTINCT FROM OLD.scan_sha256) THEN               -- Migration C
  RAISE EXCEPTION 'A scan verdict is final';
 END IF;
 IF NEW.scan_status IN ('clean','infected') AND OLD.scan_status = 'pending' THEN NEW.scanned_at = now(); END IF;
 IF NEW.scan_attempts < OLD.scan_attempts THEN RAISE EXCEPTION 'Scan attempts cannot be reset'; END IF;
 -- Release.
 IF OLD.bucket = 'careers-cv' AND NEW.bucket <> 'careers-cv' THEN RAISE EXCEPTION 'A released document cannot return to quarantine'; END IF;
 IF OLD.released_at IS NOT NULL AND NEW.released_at IS DISTINCT FROM OLD.released_at THEN RAISE EXCEPTION 'A release cannot be altered'; END IF;
 IF OLD.released_at IS NULL AND NEW.released_at IS NOT NULL THEN
  IF NEW.deleted_at IS NOT NULL THEN RAISE EXCEPTION 'A deleted document cannot be released'; END IF;
  -- Migration C: nothing is released for an anonymized application (waits for an erasure in progress).
  PERFORM 1 FROM public.careers_applications AS a WHERE a.id = OLD.application_id AND a.anonymized_at IS NULL FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION 'A document of an anonymized application cannot be released'; END IF;
  NEW.released_at = now();
 END IF;
 IF OLD.deleted_at IS NOT NULL AND NEW.deleted_at IS DISTINCT FROM OLD.deleted_at THEN RAISE EXCEPTION 'A deleted document stays deleted'; END IF;
 RETURN NEW;
END $$;

-- 7. Download grants. Identical to the installed function except that both document checks also require an application
--    that is not anonymized (Migration C).
CREATE OR REPLACE FUNCTION public.careers_guard_download_grant() RETURNS trigger LANGUAGE plpgsql SET search_path = pg_catalog AS $$
BEGIN
 IF TG_OP = 'INSERT' THEN
  NEW.id = gen_random_uuid(); NEW.authorized_at = now(); NEW.used_at = NULL;
  IF NEW.expires_at IS NULL OR NEW.expires_at <= now() OR NEW.expires_at > now() + interval '5 minutes' THEN RAISE EXCEPTION 'Invalid download grant lifetime'; END IF;
  -- R2: issuing waits for an erasure in progress and then sees its result.
  PERFORM 1 FROM public.careers_applications AS a WHERE a.id = NEW.application_id AND a.anonymized_at IS NULL FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Only a clean, released document can be downloaded'; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.careers_application_documents AS d JOIN public.careers_applications AS a ON a.id = d.application_id
                 WHERE d.id = NEW.document_id AND d.application_id = NEW.application_id AND a.anonymized_at IS NULL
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
 IF NOT EXISTS (SELECT 1 FROM public.careers_application_documents AS d JOIN public.careers_applications AS a ON a.id = d.application_id
                WHERE d.id = OLD.document_id AND d.application_id = OLD.application_id AND a.anonymized_at IS NULL
                AND d.inspection_status = 'passed' AND d.scan_status = 'clean' AND d.released_at IS NOT NULL AND d.deleted_at IS NULL) THEN
  RAISE EXCEPTION 'Only a clean, released document can be downloaded';
 END IF;
 NEW.used_at = now(); RETURN NEW;
END $$;

-- 7a (R2). Append-only tables. Identical to the installed function except for one exception, for erasure only: the backend
--    may empty the candidate link of a history or consent row, and nothing else, once its application is anonymized.
CREATE OR REPLACE FUNCTION public.careers_block_change() RETURNS trigger LANGUAGE plpgsql SET search_path = pg_catalog AS $$
BEGIN
 IF TG_OP = 'UPDATE' AND TG_TABLE_NAME IN ('careers_application_events','careers_consents') AND current_user = 'service_role' THEN
  IF OLD.candidate_id IS NOT NULL AND NEW.candidate_id IS NULL AND OLD.application_id IS NOT NULL
     AND (to_jsonb(NEW) - 'candidate_id') = (to_jsonb(OLD) - 'candidate_id')
     AND EXISTS (SELECT 1 FROM public.careers_applications AS a WHERE a.id = OLD.application_id AND a.anonymized_at IS NOT NULL) THEN
   RETURN NEW;
  END IF;
 END IF;
 RAISE EXCEPTION '% is append-only', TG_TABLE_NAME;
END $$;
GRANT UPDATE (candidate_id) ON public.careers_application_events, public.careers_consents TO service_role;

-- 7b (R2). What an anonymized application leaves behind. Runs in the same statement as the anonymization, so there is no
--    moment at which the application is anonymized and one of these still names or leads to the person: file names and
--    notes are replaced by the fixed marker (the existing guards allow exactly that), later applications stop pointing
--    here, history and consent rows keep the application but lose the candidate, and the stored fingerprint of the
--    submitted details is removed (a repeated submission is then refused instead of answered).
CREATE FUNCTION public.careers_erase_application_links() RETURNS trigger LANGUAGE plpgsql SET search_path = pg_catalog AS $$
BEGIN
 UPDATE public.careers_application_documents SET original_filename = '[redacted]' WHERE application_id = NEW.id AND original_filename <> '[redacted]';
 UPDATE public.careers_application_notes SET body = '[redacted]' WHERE application_id = NEW.id AND body <> '[redacted]';
 UPDATE public.careers_applications SET repeat_of = NULL WHERE repeat_of = NEW.id;
 UPDATE public.careers_application_events SET candidate_id = NULL WHERE application_id = NEW.id AND candidate_id IS NOT NULL;
 UPDATE public.careers_consents SET candidate_id = NULL WHERE application_id = NEW.id AND candidate_id IS NOT NULL;
 UPDATE public.careers_upload_intents SET payload_sha256 = NULL WHERE idempotency_key = NEW.idempotency_key AND payload_sha256 IS NOT NULL;
 RETURN NULL;
END $$;
REVOKE ALL ON FUNCTION public.careers_erase_application_links() FROM PUBLIC, anon, authenticated;
CREATE TRIGGER careers_erase_application_links AFTER UPDATE ON public.careers_applications FOR EACH ROW
 WHEN (OLD.anonymized_at IS NULL AND NEW.anonymized_at IS NOT NULL) EXECUTE FUNCTION public.careers_erase_application_links();

-- 8. Using a download grant. Staff can no longer mark a grant as used by writing to the table. The only route is the
--    function below: it needs the secret token itself (not the grant's id), acts only for the signed-in staff member, and
--    the unchanged trigger above re-checks staff status, expiry, single use and the document at that moment.
--    It must change a column staff may no longer change, so it runs as a restricted role that can do nothing else.
REVOKE UPDATE (used_at) ON public.careers_download_grants FROM authenticated;
DROP POLICY careers_grants_use_own ON public.careers_download_grants;

CREATE ROLE sync_careers_grant_consumer NOLOGIN NOINHERIT NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS;
GRANT sync_careers_grant_consumer TO CURRENT_USER;                     -- temporary, revoked below
GRANT USAGE, CREATE ON SCHEMA public TO sync_careers_grant_consumer;   -- CREATE is temporary, revoked below
GRANT SELECT (id, document_id, application_id, actor_user_id, token_sha256, used_at) ON public.careers_download_grants TO sync_careers_grant_consumer;
GRANT UPDATE (used_at) ON public.careers_download_grants TO sync_careers_grant_consumer;
GRANT SELECT (id, application_id, inspection_status, scan_status, released_at, deleted_at) ON public.careers_application_documents TO sync_careers_grant_consumer;
GRANT SELECT (id, anonymized_at) ON public.careers_applications TO sync_careers_grant_consumer;
GRANT EXECUTE ON FUNCTION public.careers_actor() TO sync_careers_grant_consumer;
-- careers_role() belongs to its own restricted role, so only that role can let another role call it. Same temporary,
-- inherit-only membership as the approved role-check repair of 7 Dec 2026; removed two lines below.
GRANT sync_careers_role_reader TO CURRENT_USER WITH INHERIT TRUE, SET FALSE;
GRANT EXECUTE ON FUNCTION public.careers_role() TO sync_careers_grant_consumer;
REVOKE sync_careers_role_reader FROM CURRENT_USER;
CREATE POLICY careers_grants_consume_read ON public.careers_download_grants FOR SELECT TO sync_careers_grant_consumer USING (actor_user_id = public.careers_actor());
CREATE POLICY careers_grants_consume ON public.careers_download_grants FOR UPDATE TO sync_careers_grant_consumer
 USING (actor_user_id = public.careers_actor()) WITH CHECK (actor_user_id = public.careers_actor());
CREATE POLICY careers_documents_consume_read ON public.careers_application_documents FOR SELECT TO sync_careers_grant_consumer USING (true);
CREATE POLICY careers_applications_consume_read ON public.careers_applications FOR SELECT TO sync_careers_grant_consumer USING (true);

CREATE FUNCTION public.careers_use_download_grant(p_token text) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE g record;
BEGIN
 IF p_token IS NULL OR char_length(p_token) NOT BETWEEN 32 AND 200 THEN RETURN jsonb_build_object('ok', false); END IF;
 BEGIN
  -- Two simultaneous calls: the second waits for the first, then finds the grant already used.
  UPDATE public.careers_download_grants AS t SET used_at = now()
   WHERE t.token_sha256 = encode(sha256(convert_to(p_token, 'UTF8')), 'hex') AND t.actor_user_id = public.careers_actor() AND t.used_at IS NULL
   RETURNING t.id, t.document_id, t.application_id INTO g;
 EXCEPTION WHEN raise_exception THEN RETURN jsonb_build_object('ok', false);   -- one answer for every refusal
 END;
 IF g.id IS NULL THEN RETURN jsonb_build_object('ok', false); END IF;
 RETURN jsonb_build_object('ok', true, 'grant_id', g.id, 'document_id', g.document_id, 'application_id', g.application_id);
END $$;
ALTER FUNCTION public.careers_use_download_grant(text) OWNER TO sync_careers_grant_consumer;
REVOKE ALL ON FUNCTION public.careers_use_download_grant(text) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.careers_use_download_grant(text) TO authenticated;   -- the staff member's own session only, never the backend key

-- 9. Opening a submission attempt (backend only). Re-checks the vacancy, caps the number of outstanding upload addresses, and
--    chooses the storage location itself: the browser never names a path.
CREATE FUNCTION public.careers_upload_intent_open(p_slug text, p_token_sha256 text, p_ttl interval, p_max_open_job integer, p_max_open_total integer)
 RETURNS jsonb LANGUAGE plpgsql SET search_path = pg_catalog AS $$
DECLARE j uuid; n_job integer; n_all integer; r record;
BEGIN
 IF p_token_sha256 IS NULL OR p_token_sha256 !~ '^[0-9a-f]{64}$' OR p_ttl IS NULL OR p_ttl < interval '1 minute' OR p_ttl > interval '60 minutes'
    OR p_max_open_job IS NULL OR p_max_open_job NOT BETWEEN 1 AND 1000 OR p_max_open_total IS NULL OR p_max_open_total NOT BETWEEN 1 AND 10000 THEN
  RAISE EXCEPTION 'Invalid submission attempt parameters';
 END IF;
 IF NOT public.careers_native_applications_enabled() THEN RETURN jsonb_build_object('ok', false, 'code', 'disabled'); END IF;
 -- Count and insert as one step (R2). Every attempt counts for 135 minutes from the real moment it was opened, whether
 -- it was finished, refused, removed early or left to lapse: the signed upload address issued for it (seconds after
 -- this call) stays usable for two hours whatever became of the attempt, and 15 minutes are kept as a margin.
 -- The vacancy is checked after the wait for the lock, at the real current time.
 PERFORM pg_advisory_xact_lock(7304110001);
 SELECT x.id INTO j FROM public.careers_jobs AS x WHERE x.slug = p_slug AND x.status = 'active' AND (x.expires_at IS NULL OR x.expires_at > clock_timestamp()) AND x.application_method = 'native';
 IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'code', 'closed'); END IF;
 SELECT count(*) FILTER (WHERE i.job_id = j), count(*) INTO n_job, n_all FROM public.careers_upload_intents AS i
  WHERE i.created_at > clock_timestamp() - interval '135 minutes';
 IF n_job >= p_max_open_job OR n_all >= p_max_open_total THEN RETURN jsonb_build_object('ok', false, 'code', 'busy'); END IF;
 INSERT INTO public.careers_upload_intents (job_id, storage_path, idempotency_key, created_at, expires_at, token_sha256)
  VALUES (j, gen_random_uuid()::text || '/' || gen_random_uuid()::text, gen_random_uuid(), clock_timestamp(), clock_timestamp() + p_ttl, p_token_sha256)
  RETURNING id, storage_path, expires_at INTO r;
 RETURN jsonb_build_object('ok', true, 'attempt_id', r.id, 'storage_path', r.storage_path, 'expires_at', r.expires_at);
END $$;

-- 10. Finalizing an application (backend only): candidate or match suggestion, application, document record and both
--     consent records are written together or not at all. Expected refusals return a code and write nothing; any
--     unexpected error undoes the whole call. A repeated call for a finished attempt returns the first result if the
--     details are identical and refuses otherwise; it never returns anything but the reference.
CREATE FUNCTION public.careers_submit_application(p_attempt uuid, p_token_sha256 text, p_payload jsonb, p_file jsonb)
 RETURNS jsonb LANGUAGE plpgsql SET search_path = pg_catalog AS $$
DECLARE it public.careers_upload_intents; ph text; lang text; notice uuid; em text; matched uuid; cand uuid; rep uuid; app record; pool boolean;
 v jsonb; k text;
BEGIN
 IF p_payload IS NULL OR jsonb_typeof(p_payload) <> 'object' OR p_token_sha256 IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'invalid'); END IF;
 ph := encode(sha256(convert_to(p_payload::text, 'UTF8')), 'hex');
 SELECT i.* INTO it FROM public.careers_upload_intents AS i WHERE i.id = p_attempt AND i.token_sha256 = p_token_sha256 FOR UPDATE;
 IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'code', 'attempt_unknown'); END IF;
 IF it.consumed_at IS NOT NULL THEN
  IF it.payload_sha256 IS DISTINCT FROM ph THEN RETURN jsonb_build_object('ok', false, 'code', 'conflict'); END IF;
  RETURN jsonb_build_object('ok', true, 'replayed', true, 'reference', (SELECT a.reference FROM public.careers_applications AS a WHERE a.idempotency_key = it.idempotency_key));
 END IF;
 -- R2: every deadline below is judged at the real current time, after the wait for the attempt's row.
 IF it.removed_at IS NOT NULL OR it.expires_at <= clock_timestamp() THEN RETURN jsonb_build_object('ok', false, 'code', 'attempt_expired'); END IF;
 -- The vacancy is checked again now, not only when the form was opened; the row lock makes a closure in progress win.
 IF NOT public.careers_native_applications_enabled() THEN RETURN jsonb_build_object('ok', false, 'code', 'disabled'); END IF;
 PERFORM 1 FROM public.careers_jobs AS j WHERE j.id = it.job_id AND j.status = 'active' AND (j.expires_at IS NULL OR j.expires_at > clock_timestamp()) AND j.application_method = 'native' FOR SHARE;
 IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'code', 'closed'); END IF;
 -- Privacy notice: the version in force now for this language, chosen by the database, never by the browser.
 lang := p_payload ->> 'language';
 IF lang IS NULL OR lang NOT IN ('en','es') THEN RETURN jsonb_build_object('ok', false, 'code', 'invalid'); END IF;
 SELECT n.id INTO notice FROM public.careers_privacy_notices AS n WHERE n.language = lang AND n.effective_from <= clock_timestamp() ORDER BY n.effective_from DESC, n.created_at DESC, n.id LIMIT 1;
 IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'code', 'notice_unavailable'); END IF;
 IF (p_payload ->> 'notice_id') IS DISTINCT FROM notice::text THEN RETURN jsonb_build_object('ok', false, 'code', 'notice_changed'); END IF;
 IF (p_payload -> 'recruitment_consent') IS DISTINCT FROM 'true'::jsonb THEN RETURN jsonb_build_object('ok', false, 'code', 'consent_required'); END IF;
 IF jsonb_typeof(p_payload -> 'talent_pool_consent') IS DISTINCT FROM 'boolean' THEN RETURN jsonb_build_object('ok', false, 'code', 'invalid'); END IF;
 pool := (p_payload ->> 'talent_pool_consent')::boolean;
 -- Details: text only, trimmed, required ones present, none longer than its column allows.
 v := '{}'::jsonb;
 FOREACH k IN ARRAY ARRAY['first_name','last_name','email','phone','location','position','linkedin_url','comments'] LOOP
  IF p_payload ? k AND jsonb_typeof(p_payload -> k) NOT IN ('string','null') THEN RETURN jsonb_build_object('ok', false, 'code', 'invalid'); END IF;
  v := v || jsonb_build_object(k, nullif(btrim(p_payload ->> k), ''));
 END LOOP;
 IF coalesce(v ->> 'first_name', v ->> 'last_name') IS NULL OR (v ->> 'first_name') IS NULL OR (v ->> 'last_name') IS NULL OR (v ->> 'email') IS NULL
    OR (v ->> 'phone') IS NULL OR (v ->> 'location') IS NULL OR (v ->> 'position') IS NULL
    OR char_length(v ->> 'first_name') > 100 OR char_length(v ->> 'last_name') > 100 OR char_length(v ->> 'email') > 255 OR char_length(v ->> 'phone') > 40
    OR char_length(v ->> 'location') > 160 OR char_length(v ->> 'position') > 160 OR char_length(coalesce(v ->> 'linkedin_url', '')) > 300
    OR char_length(coalesce(v ->> 'comments', '')) > 4000 OR (v ->> 'email') !~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]{2,}$' THEN
  RETURN jsonb_build_object('ok', false, 'code', 'invalid');
 END IF;
 IF p_file IS NULL OR jsonb_typeof(p_file) <> 'object' OR jsonb_typeof(p_file -> 'size_bytes') IS DISTINCT FROM 'number'
    OR coalesce(p_file ->> 'sha256', '') !~ '^[0-9a-f]{64}$' OR char_length(coalesce(btrim(p_file ->> 'filename'), '')) NOT BETWEEN 1 AND 255
    OR (p_file ->> 'size_bytes') !~ '^[0-9]{1,8}$' OR (p_file ->> 'size_bytes')::integer NOT BETWEEN 1 AND 10485760 THEN
  RETURN jsonb_build_object('ok', false, 'code', 'cv_invalid');
 END IF;
 em := lower(v ->> 'email');
 -- Two submissions with the same email are processed one after the other, so they cannot both create a candidate.
 PERFORM pg_advisory_xact_lock(hashtextextended('careers_email:' || em, 0));
 -- R2: that wait took real time. The attempt and the vacancy are checked once more, immediately before anything is written
 -- (the vacancy row is already locked, so only its expiry date can have passed).
 IF it.expires_at <= clock_timestamp() THEN RETURN jsonb_build_object('ok', false, 'code', 'attempt_expired'); END IF;
 IF NOT EXISTS (SELECT 1 FROM public.careers_jobs AS j WHERE j.id = it.job_id AND (j.expires_at IS NULL OR j.expires_at > clock_timestamp())) THEN
  RETURN jsonb_build_object('ok', false, 'code', 'closed');
 END IF;
 -- R3: and the privacy notice in force is chosen again, for the same reason. If it is no longer the one presented, nothing is written.
 IF (SELECT n.id FROM public.careers_privacy_notices AS n WHERE n.language = lang AND n.effective_from <= clock_timestamp() ORDER BY n.effective_from DESC, n.created_at DESC, n.id LIMIT 1) IS DISTINCT FROM notice THEN
  RETURN jsonb_build_object('ok', false, 'code', 'notice_changed');
 END IF;
 -- A matching email never merges or overwrites: the existing person becomes a suggestion for an Admin to decide.
 SELECT c.id INTO matched FROM public.careers_candidates AS c WHERE c.email_normalized = em AND c.anonymized_at IS NULL AND c.merged_into IS NULL ORDER BY c.created_at, c.id LIMIT 1;
 IF matched IS NULL THEN
  INSERT INTO public.careers_candidates (first_name, last_name, email, phone, current_location, current_position, linkedin_url, preferred_language, talent_pool)
   VALUES (v ->> 'first_name', v ->> 'last_name', v ->> 'email', v ->> 'phone', v ->> 'location', v ->> 'position', v ->> 'linkedin_url', lang, pool) RETURNING id INTO cand;
 END IF;
 -- A separate, deliberate application for the same vacancy is accepted and flagged, never dropped.
 SELECT a.id INTO rep FROM public.careers_applications AS a WHERE a.job_id = it.job_id AND a.submitted_email_normalized = em AND a.anonymized_at IS NULL ORDER BY a.submitted_at, a.id LIMIT 1;
 INSERT INTO public.careers_applications (job_id, candidate_id, matched_candidate_id, match_status, repeat_of, language, submitted_first_name, submitted_last_name,
   submitted_email, submitted_phone, submitted_location, submitted_position, submitted_linkedin_url, comments, source, idempotency_key)
  VALUES (it.job_id, cand, matched, CASE WHEN matched IS NULL THEN 'new' ELSE 'suggested' END, rep, lang, v ->> 'first_name', v ->> 'last_name',
   v ->> 'email', v ->> 'phone', v ->> 'location', v ->> 'position', v ->> 'linkedin_url', v ->> 'comments', 'web_form', it.idempotency_key)
  RETURNING id, reference INTO app;
 INSERT INTO public.careers_application_documents (application_id, storage_path, original_filename, detected_type, size_bytes, sha256)
  VALUES (app.id, it.storage_path, btrim(p_file ->> 'filename'), 'pdf', (p_file ->> 'size_bytes')::integer, p_file ->> 'sha256');
 INSERT INTO public.careers_consents (application_id, candidate_id, purpose, action, notice_id, language, provenance) VALUES
  (app.id, cand, 'recruitment', 'granted', notice, lang, 'web_form'),
  (app.id, cand, 'talent_pool', CASE WHEN pool THEN 'granted' ELSE 'declined' END, notice, lang, 'web_form');
 UPDATE public.careers_upload_intents SET consumed_at = now(), payload_sha256 = ph WHERE id = it.id;
 RETURN jsonb_build_object('ok', true, 'replayed', false, 'reference', app.reference);
END $$;

-- 11. Recording the two security results (backend only). Each result is stored with the checksum the checking service
--     reports for the bytes it examined; a different checksum, an unknown value or a missing engine name is never stored
--     as a result and counts as a failed attempt. Stored results are final (trigger above), so repeating a call is harmless.
CREATE FUNCTION public.careers_record_document_checks(p_document uuid, p_sha256 text, p_inspection text, p_inspection_engine text, p_scan text, p_scan_engine text)
 RETURNS jsonb LANGUAGE plpgsql SET search_path = pg_catalog AS $$
DECLARE d public.careers_application_documents; bad text;
BEGIN
 SELECT x.* INTO d FROM public.careers_application_documents AS x WHERE x.id = p_document FOR UPDATE;
 IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'code', 'document_unknown'); END IF;
 IF d.deleted_at IS NOT NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'document_removed'); END IF;
 bad := CASE
  WHEN p_sha256 IS DISTINCT FROM d.sha256 THEN 'checksum_mismatch'
  WHEN coalesce(p_inspection, '') NOT IN ('passed','rejected','error') OR coalesce(p_scan, '') NOT IN ('clean','infected','error')
    OR (p_inspection <> 'error' AND coalesce(btrim(p_inspection_engine), '') = '') OR (p_scan <> 'error' AND coalesce(btrim(p_scan_engine), '') = '') THEN 'malformed_result' END;
 IF bad IS NOT NULL THEN
  UPDATE public.careers_application_documents SET scan_status = 'failed', scan_attempts = least(scan_attempts + 1, 12), scan_last_error_code = bad
   WHERE id = d.id AND scan_status = 'pending';
  RETURN jsonb_build_object('ok', false, 'code', bad);
 END IF;
 UPDATE public.careers_application_documents SET
   inspection_status = CASE WHEN inspection_status = 'pending' AND p_inspection <> 'error' THEN p_inspection ELSE inspection_status END,
   inspection_engine = CASE WHEN inspection_status = 'pending' AND p_inspection <> 'error' THEN left(btrim(p_inspection_engine), 80) ELSE inspection_engine END,
   inspection_sha256 = CASE WHEN inspection_status = 'pending' AND p_inspection <> 'error' THEN p_sha256 ELSE inspection_sha256 END,
   scan_status = CASE WHEN scan_status = 'pending' THEN CASE p_scan WHEN 'error' THEN 'failed' ELSE p_scan END ELSE scan_status END,
   scan_engine = CASE WHEN scan_status = 'pending' AND p_scan <> 'error' THEN left(btrim(p_scan_engine), 80) ELSE scan_engine END,
   scan_sha256 = CASE WHEN scan_status = 'pending' AND p_scan <> 'error' THEN p_sha256 ELSE scan_sha256 END,
   scan_attempts = CASE WHEN scan_status = 'pending' THEN least(scan_attempts + 1, 12) ELSE scan_attempts END,
   scan_last_error_code = CASE WHEN scan_status = 'pending' THEN CASE WHEN p_scan = 'error' THEN 'scanner_error' END ELSE scan_last_error_code END
  WHERE id = d.id RETURNING * INTO d;
 RETURN jsonb_build_object('ok', true, 'inspection_status', d.inspection_status, 'scan_status', d.scan_status,
  'releasable', d.inspection_status = 'passed' AND d.scan_status = 'clean' AND d.released_at IS NULL AND d.deleted_at IS NULL);
END $$;

REVOKE ALL ON FUNCTION public.careers_upload_intent_open(text, text, interval, integer, integer), public.careers_submit_application(uuid, text, jsonb, jsonb),
 public.careers_record_document_checks(uuid, text, text, text, text, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.careers_upload_intent_open(text, text, interval, integer, integer), public.careers_submit_application(uuid, text, jsonb, jsonb),
 public.careers_record_document_checks(uuid, text, text, text, text, text) TO service_role;

-- 12. Remove the temporary privileges and prove the end state inside the same transaction.
REVOKE CREATE ON SCHEMA public FROM sync_careers_grant_consumer;
REVOKE sync_careers_grant_consumer FROM CURRENT_USER;
DO $$ DECLARE u oid := 'public.careers_use_download_grant(text)'::regprocedure; f oid; BEGIN
 IF public.careers_native_applications_enabled() THEN RAISE EXCEPTION 'Native applications must stay switched off'; END IF;
 IF (SELECT acl FROM careers_c_before WHERE name = 'rows') <> concat_ws(',', (SELECT count(*) FROM public.careers_jobs), (SELECT count(*) FROM public.careers_applications),
  (SELECT count(*) FROM public.careers_candidates), (SELECT count(*) FROM public.careers_application_documents), (SELECT count(*) FROM public.careers_download_grants)) THEN
  RAISE EXCEPTION 'A record count changed';
 END IF;
 IF (SELECT count(*) FROM pg_catalog.pg_proc AS p JOIN careers_c_before AS b ON b.name = p.proname
     WHERE p.pronamespace = 'public'::regnamespace AND p.proowner = b.owner AND coalesce(p.proacl::text,'') = b.acl AND p.prosecdef = b.secdef AND coalesce(p.proconfig::text,'') = b.config) <> 6 THEN
  RAISE EXCEPTION 'Owner, permissions or settings of a replaced function changed';
 END IF;
 FOREACH f IN ARRAY ARRAY['public.careers_upload_intent_open(text, text, interval, integer, integer)'::regprocedure::oid, 'public.careers_submit_application(uuid, text, jsonb, jsonb)'::regprocedure::oid,
   'public.careers_record_document_checks(uuid, text, text, text, text, text)'::regprocedure::oid] LOOP
  IF pg_catalog.has_function_privilege('anon', f, 'EXECUTE') OR pg_catalog.has_function_privilege('public', f, 'EXECUTE') OR pg_catalog.has_function_privilege('authenticated', f, 'EXECUTE')
     OR NOT pg_catalog.has_function_privilege('service_role', f, 'EXECUTE') OR (SELECT p.prosecdef FROM pg_catalog.pg_proc AS p WHERE p.oid = f) THEN
   RAISE EXCEPTION 'Unexpected permissions on a backend function';
  END IF;
 END LOOP;
 IF pg_catalog.has_function_privilege('anon', u, 'EXECUTE') OR pg_catalog.has_function_privilege('public', u, 'EXECUTE') OR pg_catalog.has_function_privilege('service_role', u, 'EXECUTE')
    OR NOT pg_catalog.has_function_privilege('authenticated', u, 'EXECUTE')
    OR (SELECT pg_catalog.pg_get_userbyid(p.proowner) FROM pg_catalog.pg_proc AS p WHERE p.oid = u) <> 'sync_careers_grant_consumer' THEN
  RAISE EXCEPTION 'Unexpected owner or permissions on the download grant function';
 END IF;
 IF pg_catalog.has_column_privilege('authenticated', 'public.careers_download_grants', 'used_at', 'UPDATE') OR pg_catalog.has_table_privilege('authenticated', 'public.careers_download_grants', 'UPDATE')
    OR EXISTS (SELECT 1 FROM pg_catalog.pg_policy WHERE polrelid = 'public.careers_download_grants'::regclass AND polname = 'careers_grants_use_own') THEN
  RAISE EXCEPTION 'Staff can still write to download grants directly';
 END IF;
 IF EXISTS (SELECT 1 FROM pg_catalog.pg_auth_members AS m JOIN pg_catalog.pg_roles AS r ON r.oid = m.roleid WHERE r.rolname IN ('sync_careers_grant_consumer','sync_careers_role_reader') AND (m.set_option OR m.inherit_option))
    OR NOT pg_catalog.has_function_privilege('sync_careers_grant_consumer', 'public.careers_role()', 'EXECUTE')
    OR (SELECT r.rolcanlogin OR r.rolsuper OR r.rolbypassrls FROM pg_catalog.pg_roles AS r WHERE r.rolname = 'sync_careers_grant_consumer')
    OR pg_catalog.has_schema_privilege('sync_careers_grant_consumer', 'public', 'CREATE') THEN
  RAISE EXCEPTION 'The grant consumer role is not restricted as intended';
 END IF;
 IF EXISTS (SELECT 1 FROM information_schema.column_privileges WHERE table_schema = 'public' AND grantee IN ('anon','PUBLIC','authenticated')
            AND table_name IN ('careers_upload_intents','careers_application_documents') AND column_name IN ('token_sha256','payload_sha256','inspection_sha256','scan_sha256')) THEN
  RAISE EXCEPTION 'A new column is readable by staff or visitors';
 END IF;
 -- R2
 IF (SELECT count(*) FROM pg_catalog.pg_trigger WHERE tgrelid = 'public.careers_applications'::regclass AND tgname = 'careers_erase_application_links' AND tgenabled = 'O') <> 1
    OR pg_catalog.has_function_privilege('anon', 'public.careers_erase_application_links()', 'EXECUTE') OR pg_catalog.has_function_privilege('authenticated', 'public.careers_erase_application_links()', 'EXECUTE')
    OR (SELECT p.prosecdef FROM pg_catalog.pg_proc AS p WHERE p.oid = 'public.careers_erase_application_links()'::regprocedure)
    OR pg_catalog.has_column_privilege('authenticated', 'public.careers_application_events', 'candidate_id', 'UPDATE') OR pg_catalog.has_column_privilege('anon', 'public.careers_consents', 'candidate_id', 'UPDATE') THEN
  RAISE EXCEPTION 'The erasure trigger or its permissions are not as intended';
 END IF;
 IF pg_catalog.has_table_privilege('service_role', 'public.careers_upload_intents', 'TRUNCATE') OR pg_catalog.has_table_privilege('service_role', 'public.careers_application_documents', 'TRUNCATE') THEN
  RAISE EXCEPTION 'Backend holds TRUNCATE';
 END IF;
END $$;
COMMIT;
