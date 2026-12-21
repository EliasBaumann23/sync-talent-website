-- PROPOSED, NOT EXECUTED ON HOSTED. Migration F: one consistent backup snapshot, and a closed acceptance window.
-- Two additions, nothing replaced:
--   1. careers_export_snapshot(): every Careers table of the backup export in ONE SQL statement, therefore from ONE
--      database snapshot. The backup used to read its tables with one or more separate requests each; a change
--      between two of them (an application arriving, an erasure) could be half in the export. The interface the backend
--      uses offers no transaction across several requests, so a database function is the only way to read them together.
--      Invoker function: it reads with the caller's own permissions and adds none. Callable by the backend role only,
--      which already reads every one of these tables; this migration refuses to commit if that were not so.
--   2. careers_guard_acceptance_window(): while a fictional acceptance-test vacancy is active, no other native vacancy
--      can become active, and an acceptance-test vacancy cannot become active while a real native vacancy is. During the
--      acceptance run the native switch is on for the whole project; this rule keeps that window fictional-only.
-- It grants nothing to visitors or signed-in users, touches no record, no storage, not the native switch. One transaction.
BEGIN;
SET LOCAL lock_timeout = '5s';
DO $$ BEGIN
 IF to_regprocedure('public.careers_guard_acceptance_job()') IS NULL THEN RAISE EXCEPTION 'Migration E is not installed'; END IF;
 IF to_regprocedure('public.careers_export_snapshot()') IS NOT NULL OR to_regprocedure('public.careers_guard_acceptance_window()') IS NOT NULL THEN RAISE EXCEPTION 'Migration F is already installed'; END IF;
 IF public.careers_native_applications_enabled() THEN RAISE EXCEPTION 'Native applications must be switched off'; END IF;
END $$;

-- 1. The export snapshot. A single SELECT: PostgreSQL evaluates every sub-select of one statement against the same snapshot.
CREATE FUNCTION public.careers_export_snapshot() RETURNS jsonb LANGUAGE sql STABLE SET search_path = pg_catalog AS $$
 SELECT jsonb_build_object('format', 'sync-careers-export/2', 'created_at', statement_timestamp(), 'snapshot', pg_current_snapshot()::text, 'tables', jsonb_build_object(
  'careers_retention_settings', (SELECT coalesce(jsonb_agg(to_jsonb(t) ORDER BY t.id), '[]'::jsonb) FROM public.careers_retention_settings AS t),
  'careers_privacy_notices', (SELECT coalesce(jsonb_agg(to_jsonb(t) ORDER BY t.id), '[]'::jsonb) FROM public.careers_privacy_notices AS t),
  'careers_admin_users', (SELECT coalesce(jsonb_agg(to_jsonb(t) ORDER BY t.user_id), '[]'::jsonb) FROM public.careers_admin_users AS t),
  'careers_clients', (SELECT coalesce(jsonb_agg(to_jsonb(t) ORDER BY t.id), '[]'::jsonb) FROM public.careers_clients AS t),
  'careers_jobs', (SELECT coalesce(jsonb_agg(to_jsonb(t) ORDER BY t.id), '[]'::jsonb) FROM public.careers_jobs AS t),
  'careers_job_events', (SELECT coalesce(jsonb_agg(to_jsonb(t) ORDER BY t.id), '[]'::jsonb) FROM public.careers_job_events AS t),
  'careers_candidates', (SELECT coalesce(jsonb_agg(to_jsonb(t) ORDER BY t.id), '[]'::jsonb) FROM public.careers_candidates AS t),
  'careers_applications', (SELECT coalesce(jsonb_agg(to_jsonb(t) ORDER BY t.id), '[]'::jsonb) FROM public.careers_applications AS t),
  'careers_application_documents', (SELECT coalesce(jsonb_agg(to_jsonb(t) ORDER BY t.id), '[]'::jsonb) FROM public.careers_application_documents AS t),
  'careers_consents', (SELECT coalesce(jsonb_agg(to_jsonb(t) ORDER BY t.id), '[]'::jsonb) FROM public.careers_consents AS t),
  'careers_application_notes', (SELECT coalesce(jsonb_agg(to_jsonb(t) ORDER BY t.id), '[]'::jsonb) FROM public.careers_application_notes AS t),
  'careers_application_events', (SELECT coalesce(jsonb_agg(to_jsonb(t) ORDER BY t.id), '[]'::jsonb) FROM public.careers_application_events AS t),
  'careers_data_requests', (SELECT coalesce(jsonb_agg(to_jsonb(t) ORDER BY t.id), '[]'::jsonb) FROM public.careers_data_requests AS t),
  'careers_erasure_log', (SELECT coalesce(jsonb_agg(to_jsonb(t) ORDER BY t.id), '[]'::jsonb) FROM public.careers_erasure_log AS t),
  'careers_email_outbox', (SELECT coalesce(jsonb_agg(to_jsonb(t) ORDER BY t.id), '[]'::jsonb) FROM public.careers_email_outbox AS t),
  'careers_public_positions', (SELECT coalesce(jsonb_agg(to_jsonb(t) ORDER BY t.slug), '[]'::jsonb) FROM public.careers_public_positions AS t)))
$$;
REVOKE ALL ON FUNCTION public.careers_export_snapshot() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.careers_export_snapshot() TO service_role;

-- 2. The acceptance window. Invoker function; staff sessions read every vacancy, the backend role too. The advisory
--    lock makes two activations in the same instant wait for each other, so neither can miss the other.
CREATE FUNCTION public.careers_guard_acceptance_window() RETURNS trigger LANGUAGE plpgsql SET search_path = pg_catalog AS $$
BEGIN
 IF NEW.status = 'active' AND NEW.application_method = 'native'
    AND (TG_OP = 'INSERT' OR OLD.status IS DISTINCT FROM 'active' OR OLD.application_method IS DISTINCT FROM 'native') THEN
  PERFORM pg_advisory_xact_lock(hashtext('careers_acceptance_window'));
  IF left(NEW.slug, 16) = 'acceptance-test-' THEN
   IF EXISTS (SELECT 1 FROM public.careers_jobs AS j WHERE j.status = 'active' AND j.application_method = 'native' AND left(j.slug, 16) <> 'acceptance-test-') THEN
    RAISE EXCEPTION 'An acceptance-test vacancy cannot be active while a real native vacancy is active';
   END IF;
  ELSIF EXISTS (SELECT 1 FROM public.careers_jobs AS j WHERE j.status = 'active' AND left(j.slug, 16) = 'acceptance-test-') THEN
   RAISE EXCEPTION 'A native vacancy cannot become active while an acceptance-test vacancy is active';
  END IF;
 END IF;
 RETURN NEW;
END $$;
REVOKE ALL ON FUNCTION public.careers_guard_acceptance_window() FROM PUBLIC, anon, authenticated;
CREATE TRIGGER careers_guard_acceptance_window BEFORE INSERT OR UPDATE ON public.careers_jobs FOR EACH ROW EXECUTE FUNCTION public.careers_guard_acceptance_window();

-- End state, checked before anything is committed.
DO $$ DECLARE s oid := 'public.careers_export_snapshot()'::regprocedure; w oid := 'public.careers_guard_acceptance_window()'::regprocedure; t text; BEGIN
 IF has_function_privilege('anon', s, 'EXECUTE') OR has_function_privilege('authenticated', s, 'EXECUTE') OR NOT has_function_privilege('service_role', s, 'EXECUTE')
    OR has_function_privilege('anon', w, 'EXECUTE') OR has_function_privilege('authenticated', w, 'EXECUTE')
    OR (SELECT bool_or(prosecdef) FROM pg_proc WHERE oid IN (s, w)) THEN RAISE EXCEPTION 'Unexpected permissions on the Migration F functions'; END IF;
 IF (SELECT p.provolatile <> 's' OR l.lanname <> 'sql' FROM pg_proc AS p JOIN pg_language AS l ON l.oid = p.prolang WHERE p.oid = s) THEN RAISE EXCEPTION 'The snapshot function must be one STABLE SQL statement'; END IF;
 -- The snapshot adds no access: the backend role must already read every exported table.
 FOREACH t IN ARRAY ARRAY['careers_retention_settings','careers_privacy_notices','careers_admin_users','careers_clients','careers_jobs','careers_job_events','careers_candidates','careers_applications',
   'careers_application_documents','careers_consents','careers_application_notes','careers_application_events','careers_data_requests','careers_erasure_log','careers_email_outbox','careers_public_positions'] LOOP
  IF NOT has_table_privilege('service_role', 'public.'||t, 'SELECT') THEN RAISE EXCEPTION 'The backend role cannot read %; this migration does not grant it', t; END IF;
 END LOOP;
 IF public.careers_native_applications_enabled() THEN RAISE EXCEPTION 'Native applications must stay switched off'; END IF;
 IF (SELECT string_agg(tgname, ',' ORDER BY tgname) FROM pg_trigger WHERE tgrelid = 'public.careers_jobs'::regclass AND NOT tgisinternal AND tgenabled = 'O')
    <> 'careers_guard_acceptance_job,careers_guard_acceptance_window,careers_sync_public_and_audit,careers_validate_job' THEN RAISE EXCEPTION 'Unexpected triggers on careers_jobs'; END IF;
END $$;
COMMIT;
