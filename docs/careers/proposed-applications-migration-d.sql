-- PROPOSAL ONLY: Migration D, revision 1 (atomic security results). NOT EXECUTED ON THE HOSTED DATABASE.
-- Submit through the Supabase migration tool only after explicit approval. One transaction; any failure undoes everything.
-- Replaces the body of 2 existing functions: careers_guard_document and careers_record_document_checks.
-- Owners, permissions, signatures, settings and triggers are untouched. No table, column, constraint, index, policy,
-- role, permission, bucket, schedule or extension is created or changed; no existing row is changed; native applications stay off.
-- The reuse period of a stored pair of results is written as interval '24 hours' in both functions and nowhere else.
BEGIN;
SET LOCAL lock_timeout = '5s';

-- 0. State before, kept only for the end-state assertions below.
CREATE TEMP TABLE careers_d_before ON COMMIT DROP AS
 SELECT p.proname AS name, p.proowner AS owner, coalesce(p.proacl::text,'') AS acl, p.prosecdef AS secdef, coalesce(p.proconfig::text,'') AS config,
  pg_catalog.pg_get_function_identity_arguments(p.oid) AS args
 FROM pg_catalog.pg_proc AS p WHERE p.pronamespace = 'public'::regnamespace AND p.proname IN ('careers_guard_document','careers_record_document_checks')
 UNION ALL SELECT 'rows', 0, concat_ws(',', (SELECT count(*) FROM public.careers_jobs), (SELECT count(*) FROM public.careers_applications),
  (SELECT count(*) FROM public.careers_candidates), (SELECT count(*) FROM public.careers_application_documents), (SELECT count(*) FROM public.careers_application_events)), false, '', '';
DO $$ BEGIN
 IF (SELECT count(*) FROM careers_d_before WHERE name <> 'rows') <> 2 THEN RAISE EXCEPTION 'Migration C is not installed'; END IF;
 -- The new rules never leave one positive result without the other. No stored document may already be in that state.
 IF EXISTS (SELECT 1 FROM public.careers_application_documents AS d WHERE (d.inspection_status = 'passed' AND d.scan_status IN ('pending','failed'))
            OR (d.scan_status = 'clean' AND d.inspection_status = 'pending')) THEN
  RAISE EXCEPTION 'A stored document holds one positive result without the other; decide it before this migration';
 END IF;
END $$;

-- 1. Document rules. Identical to the installed function except for the passages marked "Migration D".
--    Before release, a positive result is no longer final on its own: the two positive results exist only as a pair
--    written by ONE row update, a negative result replaces a positive one, and a pair can be withdrawn (both together).
--    A negative result, and every result of a released document, stays final. Release needs a pair younger than 24 hours.
CREATE OR REPLACE FUNCTION public.careers_guard_document() RETURNS trigger LANGUAGE plpgsql SET search_path = pg_catalog AS $$
DECLARE t timestamptz; i_new boolean; s_new boolean;   -- Migration D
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
 -- Migration D: the row is locked by this update; every time below is the real time after that lock.
 t := clock_timestamp();
 -- Check 1: inspection. Migration D: rejected is final; every result of a released document is final; before release
 -- "passed" may be replaced by "rejected" or withdrawn (back to pending), but never edited in place.
 IF OLD.inspection_status = 'rejected' OR OLD.released_at IS NOT NULL OR (OLD.inspection_status = 'passed' AND NEW.inspection_status = 'passed') THEN
  IF NEW.inspection_status IS DISTINCT FROM OLD.inspection_status OR NEW.inspection_engine IS DISTINCT FROM OLD.inspection_engine
     OR NEW.inspected_at IS DISTINCT FROM OLD.inspected_at OR NEW.inspection_sha256 IS DISTINCT FROM OLD.inspection_sha256 THEN
   RAISE EXCEPTION 'An inspection result is final';
  END IF;
 ELSIF NEW.inspection_status = 'pending' THEN
  IF OLD.inspection_status = 'passed' THEN NEW.inspection_engine = NULL; NEW.inspected_at = NULL; NEW.inspection_sha256 = NULL; END IF;   -- withdrawn
 ELSE
  NEW.inspected_at = t;   -- a result stored now (pending -> passed | rejected, passed -> rejected)
 END IF;
 -- Check 2: malware scan. Migration D: infected is final; every result of a released document is final; before release
 -- "clean" may be replaced by "infected" or withdrawn (pending | failed), never edited in place. failed -> pending or
 -- infected only (revision 1: an infection found while a scan had failed is stored, and is final like any other).
 IF OLD.scan_status = 'infected' OR OLD.released_at IS NOT NULL OR (OLD.scan_status = 'clean' AND NEW.scan_status = 'clean') THEN
  IF NEW.scan_status IS DISTINCT FROM OLD.scan_status OR NEW.scan_engine IS DISTINCT FROM OLD.scan_engine
     OR NEW.scanned_at IS DISTINCT FROM OLD.scanned_at OR NEW.scan_sha256 IS DISTINCT FROM OLD.scan_sha256 THEN
   RAISE EXCEPTION 'A scan verdict is final';
  END IF;
 ELSIF OLD.scan_status = 'failed' AND NEW.scan_status NOT IN ('failed','pending','infected') THEN
  RAISE EXCEPTION 'A scan verdict is final';   -- a failed scan may only be queued again or found infected, never released
 ELSIF OLD.scan_status = 'clean' AND NEW.scan_status IN ('pending','failed') THEN
  NEW.scan_engine = NULL; NEW.scanned_at = NULL; NEW.scan_sha256 = NULL;   -- withdrawn
 ELSIF NEW.scan_status IN ('clean','infected') THEN
  NEW.scanned_at = t;     -- a verdict stored now (pending -> clean | infected, clean -> infected)
 END IF;
 -- Migration D: atomic pairing. A positive result is stored only if THIS row update also stores the other positive
 -- result, or the other result is negative (which blocks the document for good). Two separate updates can therefore
 -- never build a pair, whatever their transaction time, and a pair is withdrawn only as a pair.
 i_new := NEW.inspection_status = 'passed' AND OLD.inspection_status <> 'passed';
 s_new := NEW.scan_status = 'clean' AND OLD.scan_status <> 'clean';
 IF (i_new AND NOT (s_new OR NEW.scan_status = 'infected')) OR (s_new AND NOT (i_new OR NEW.inspection_status = 'rejected'))
    OR (NEW.inspection_status = 'passed' AND NEW.scan_status IN ('pending','failed')) OR (NEW.scan_status = 'clean' AND NEW.inspection_status = 'pending') THEN
  RAISE EXCEPTION 'The two positive results are stored and withdrawn only together';
 END IF;
 IF NEW.scan_attempts < OLD.scan_attempts THEN RAISE EXCEPTION 'Scan attempts cannot be reset'; END IF;
 -- Migration D, revision 1: the attempt ceiling. After 12 counted attempts a failed scan is not queued again and no new
 -- pair of positive results is stored, whoever asks. Negative results stay recordable; a pair stored by the 12th
 -- attempt itself can still be released while it is recent.
 IF OLD.scan_attempts >= 12 AND ((OLD.scan_status = 'failed' AND NEW.scan_status = 'pending')
    OR ((i_new OR s_new) AND NEW.inspection_status = 'passed' AND NEW.scan_status = 'clean')) THEN
  RAISE EXCEPTION 'The attempt ceiling is reached: no further scan is queued and no positive result is stored';
 END IF;
 -- Release.
 IF OLD.bucket = 'careers-cv' AND NEW.bucket <> 'careers-cv' THEN RAISE EXCEPTION 'A released document cannot return to quarantine'; END IF;
 IF OLD.released_at IS NOT NULL AND NEW.released_at IS DISTINCT FROM OLD.released_at THEN RAISE EXCEPTION 'A release cannot be altered'; END IF;
 IF OLD.released_at IS NULL AND NEW.released_at IS NOT NULL THEN
  IF NEW.deleted_at IS NOT NULL THEN RAISE EXCEPTION 'A deleted document cannot be released'; END IF;
  -- Migration D: a release is its own step, on results that were already stored.
  IF NEW.inspection_status IS DISTINCT FROM OLD.inspection_status OR NEW.scan_status IS DISTINCT FROM OLD.scan_status THEN
   RAISE EXCEPTION 'A document is released in a separate step, after both results are stored';
  END IF;
  -- Migration C: nothing is released for an anonymized application (waits for an erasure in progress).
  PERFORM 1 FROM public.careers_applications AS a WHERE a.id = OLD.application_id AND a.anonymized_at IS NULL FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION 'A document of an anonymized application cannot be released'; END IF;
  -- Migration D: the pair must be younger than 24 hours at the real time of release, after every wait above.
  -- (Without a pair the table constraint refuses the release, as before.)
  t := clock_timestamp();
  IF OLD.inspection_status = 'passed' AND OLD.scan_status = 'clean'
     AND coalesce(least(OLD.inspected_at, OLD.scanned_at) <= t - interval '24 hours', true) THEN
   RAISE EXCEPTION 'The stored results are too old to release this document';
  END IF;
  NEW.released_at = t;
 END IF;
 IF OLD.deleted_at IS NOT NULL AND NEW.deleted_at IS DISTINCT FROM OLD.deleted_at THEN RAISE EXCEPTION 'A deleted document stays deleted'; END IF;
 RETURN NEW;
END $$;

-- 2. Recording the two security results of ONE inspection (backend only). Checksum binding as before (Migration C).
--    Migration D: "passed" and "clean" are stored only together, from this one call; a positive result beside an
--    incomplete one is not stored and the attempt is counted; a negative result is always stored and replaces a stored
--    positive one before release; a pair older than 24 hours is withdrawn before anything else, so a fresh inspection
--    can be recorded; nothing changes for a released document.
CREATE OR REPLACE FUNCTION public.careers_record_document_checks(p_document uuid, p_sha256 text, p_inspection text, p_inspection_engine text, p_scan text, p_scan_engine text)
 RETURNS jsonb LANGUAGE plpgsql SET search_path = pg_catalog AS $$
DECLARE d public.careers_application_documents; bad text; t timestamptz; pair boolean; ni text; ns text; counted boolean;
BEGIN
 SELECT x.* INTO d FROM public.careers_application_documents AS x WHERE x.id = p_document FOR UPDATE;
 IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'code', 'document_unknown'); END IF;
 IF d.deleted_at IS NOT NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'document_removed'); END IF;
 t := clock_timestamp();   -- the real time after the wait for the row
 pair := d.inspection_status = 'passed' AND d.scan_status = 'clean';
 bad := CASE
  WHEN p_sha256 IS DISTINCT FROM d.sha256 THEN 'checksum_mismatch'
  WHEN coalesce(p_inspection, '') NOT IN ('passed','rejected','error') OR coalesce(p_scan, '') NOT IN ('clean','infected','error')
    OR (p_inspection <> 'error' AND coalesce(btrim(p_inspection_engine), '') = '') OR (p_scan <> 'error' AND coalesce(btrim(p_scan_engine), '') = '') THEN 'malformed_result' END;
 IF bad IS NOT NULL THEN
  IF d.released_at IS NULL THEN
   -- The stored file no longer has the checksum the stored pair was given for: the pair is withdrawn.
   IF pair AND bad = 'checksum_mismatch' THEN
    UPDATE public.careers_application_documents SET inspection_status = 'pending', scan_status = 'pending' WHERE id = d.id;
   END IF;
   UPDATE public.careers_application_documents SET scan_status = 'failed', scan_attempts = least(scan_attempts + 1, 12), scan_last_error_code = bad
    WHERE id = d.id AND scan_status = 'pending';
  END IF;
  RETURN jsonb_build_object('ok', false, 'code', bad);
 END IF;
 IF d.released_at IS NOT NULL THEN   -- released: every result is final
  RETURN jsonb_build_object('ok', true, 'inspection_status', d.inspection_status, 'scan_status', d.scan_status, 'releasable', false);
 END IF;
 -- A pair older than the reuse period authorizes nothing: it is withdrawn, and this call is then treated as the
 -- first inspection of a document without results.
 IF pair AND coalesce(least(d.inspected_at, d.scanned_at) <= t - interval '24 hours', true) THEN
  UPDATE public.careers_application_documents SET inspection_status = 'pending', scan_status = 'pending', scan_last_error_code = 'results_expired'
   WHERE id = d.id RETURNING * INTO d;
  pair := false;
 END IF;
 -- The scan result after this call.
 ns := CASE
  WHEN d.scan_status = 'infected' THEN 'infected'
  WHEN p_scan = 'infected' AND d.scan_status IN ('pending','failed','clean') THEN 'infected'   -- revision 1: also while a scan had failed
  WHEN d.scan_status = 'pending' AND p_scan = 'clean' AND (d.inspection_status = 'rejected' OR p_inspection = 'rejected'
        OR (p_inspection = 'passed' AND d.inspection_status = 'pending' AND d.scan_attempts < 12)) THEN 'clean'   -- revision 1: no new pair after 12 attempts
  WHEN d.scan_status = 'pending' THEN 'failed'   -- scanner error, "clean" beside an incomplete inspection, or the attempt ceiling
  ELSE d.scan_status END;
 -- The inspection result after this call. "passed" is stored only beside a "clean" stored by this same call, or beside "infected".
 ni := CASE
  WHEN d.inspection_status = 'rejected' THEN 'rejected'
  WHEN p_inspection = 'rejected' THEN 'rejected'
  WHEN d.inspection_status = 'pending' AND p_inspection = 'passed' AND (ns = 'infected' OR (ns = 'clean' AND d.scan_status = 'pending')) THEN 'passed'
  ELSE d.inspection_status END;
 -- An attempt is counted whenever a scan was awaited or the inspection came back incomplete.
 counted := d.scan_status = 'pending' OR p_inspection = 'error' OR p_scan = 'error';
 UPDATE public.careers_application_documents SET
   inspection_status = ni,
   inspection_engine = CASE WHEN ni IS DISTINCT FROM d.inspection_status THEN left(btrim(p_inspection_engine), 80) ELSE inspection_engine END,
   inspection_sha256 = CASE WHEN ni IS DISTINCT FROM d.inspection_status THEN p_sha256 ELSE inspection_sha256 END,
   scan_status = ns,
   scan_engine = CASE WHEN ns IN ('clean','infected') AND ns IS DISTINCT FROM d.scan_status THEN left(btrim(p_scan_engine), 80) ELSE scan_engine END,
   scan_sha256 = CASE WHEN ns IN ('clean','infected') AND ns IS DISTINCT FROM d.scan_status THEN p_sha256 ELSE scan_sha256 END,
   scan_attempts = CASE WHEN counted THEN least(scan_attempts + 1, 12) ELSE scan_attempts END,
   scan_last_error_code = CASE WHEN ns = 'failed' AND d.scan_status = 'pending' THEN CASE WHEN p_scan = 'error' THEN 'scanner_error' WHEN p_inspection = 'passed' AND d.scan_attempts >= 12 THEN 'attempts_exhausted' ELSE 'incomplete_inspection' END
                               WHEN ns IN ('clean','infected') AND ns IS DISTINCT FROM d.scan_status THEN NULL ELSE scan_last_error_code END
  WHERE id = d.id RETURNING * INTO d;
 RETURN jsonb_build_object('ok', true, 'inspection_status', d.inspection_status, 'scan_status', d.scan_status,
  'releasable', d.inspection_status = 'passed' AND d.scan_status = 'clean' AND d.released_at IS NULL AND d.deleted_at IS NULL
                AND coalesce(least(d.inspected_at, d.scanned_at) > clock_timestamp() - interval '24 hours', false));
END $$;

-- 3. End state: nothing but the two function bodies changed.
DO $$ BEGIN
 IF public.careers_native_applications_enabled() THEN RAISE EXCEPTION 'Native applications must stay switched off'; END IF;
 IF (SELECT acl FROM careers_d_before WHERE name = 'rows') <> concat_ws(',', (SELECT count(*) FROM public.careers_jobs), (SELECT count(*) FROM public.careers_applications),
  (SELECT count(*) FROM public.careers_candidates), (SELECT count(*) FROM public.careers_application_documents), (SELECT count(*) FROM public.careers_application_events)) THEN
  RAISE EXCEPTION 'A record count changed';
 END IF;
 IF (SELECT count(*) FROM pg_catalog.pg_proc AS p JOIN careers_d_before AS b ON b.name = p.proname
     WHERE p.pronamespace = 'public'::regnamespace AND p.proowner = b.owner AND coalesce(p.proacl::text,'') = b.acl AND p.prosecdef = b.secdef AND coalesce(p.proconfig::text,'') = b.config
       AND pg_catalog.pg_get_function_identity_arguments(p.oid) = b.args AND NOT p.prosecdef) <> 2
    OR (SELECT count(*) FROM pg_catalog.pg_proc AS p WHERE p.pronamespace = 'public'::regnamespace AND p.proname IN ('careers_guard_document','careers_record_document_checks')) <> 2 THEN
  RAISE EXCEPTION 'Owner, permissions, settings or signature of a replaced function changed';
 END IF;
 IF pg_catalog.has_function_privilege('anon', 'public.careers_record_document_checks(uuid, text, text, text, text, text)', 'EXECUTE')
    OR pg_catalog.has_function_privilege('authenticated', 'public.careers_record_document_checks(uuid, text, text, text, text, text)', 'EXECUTE')
    OR pg_catalog.has_function_privilege('public', 'public.careers_record_document_checks(uuid, text, text, text, text, text)', 'EXECUTE')
    OR NOT pg_catalog.has_function_privilege('service_role', 'public.careers_record_document_checks(uuid, text, text, text, text, text)', 'EXECUTE')
    OR pg_catalog.has_table_privilege('authenticated', 'public.careers_application_documents', 'UPDATE') OR pg_catalog.has_table_privilege('anon', 'public.careers_application_documents', 'SELECT')
    OR (SELECT count(*) FROM pg_catalog.pg_trigger WHERE tgrelid = 'public.careers_application_documents'::regclass AND NOT tgisinternal AND tgenabled = 'O') <> 2 THEN
  RAISE EXCEPTION 'Unexpected permissions or triggers on documents';
 END IF;
END $$;
COMMIT;
