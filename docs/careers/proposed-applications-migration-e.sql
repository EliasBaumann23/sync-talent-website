-- PROPOSED, NOT EXECUTED ON HOSTED. Migration E: fictional acceptance-test vacancies are never public.
-- A vacancy whose address (slug) starts with "acceptance-test-" exists only for the hosted acceptance run with
-- fictional data. This migration makes three things true in the database itself, whatever the site or the functions do:
--   1. such a vacancy is never copied to the public list (careers_public_positions), so it cannot appear in the public
--      vacancy list, a direct public detail request, search, the sitemap or structured data, which all read that list;
--   2. the public list cannot hold such a row at all (CHECK constraint), even through a later code defect;
--   3. the marker is permanent: a vacancy cannot gain or lose it, only an Admin (or the backend) can create one, and it
--      is always native, confidential and without a client.
-- It grants nothing to anybody, bypasses no existing rule (publication, salary, switch, history all still apply) and
-- does not touch applications, candidates, documents, storage or the native switch. One transaction.
BEGIN;
SET LOCAL lock_timeout = '5s';
DO $$ BEGIN
 IF (SELECT position('Migration D' IN prosrc) FROM pg_proc WHERE oid = 'public.careers_guard_document()'::regprocedure) = 0 THEN RAISE EXCEPTION 'Migration D is not installed'; END IF;
 IF to_regprocedure('public.careers_guard_acceptance_job()') IS NOT NULL THEN RAISE EXCEPTION 'Migration E is already installed'; END IF;
 IF EXISTS (SELECT 1 FROM public.careers_jobs WHERE left(slug, 16) = 'acceptance-test-') OR EXISTS (SELECT 1 FROM public.careers_public_positions WHERE left(slug, 16) = 'acceptance-test-') THEN
  RAISE EXCEPTION 'An acceptance-test vacancy already exists';
 END IF;
END $$;

-- 1. The public list refuses such a row.
ALTER TABLE public.careers_public_positions ADD CONSTRAINT careers_public_positions_no_acceptance CHECK (left(slug, 16) <> 'acceptance-test-');

-- 2. Publication: the same function as before, with one added condition (Migration E). Owner, SECURITY DEFINER,
--    search_path and permissions are kept by CREATE OR REPLACE. The history entry is written exactly as before.
GRANT sync_careers_audit_writer TO CURRENT_USER WITH INHERIT TRUE, SET FALSE;   -- temporary, revoked below
CREATE OR REPLACE FUNCTION public.careers_sync_public_and_audit() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE safe_payload jsonb; action text;
BEGIN
 -- Migration E: an acceptance-test vacancy is never public, whatever its status.
 IF NEW.status='active' AND left(NEW.slug, 16) <> 'acceptance-test-' THEN
  safe_payload=public.careers_public_payload(NEW);
  INSERT INTO public.careers_public_positions(slug,published_at,expires_at,payload) VALUES(NEW.slug,NEW.published_at,NEW.expires_at,safe_payload)
   ON CONFLICT(slug) DO UPDATE SET published_at=excluded.published_at,expires_at=excluded.expires_at,payload=excluded.payload;
 ELSE
  DELETE FROM public.careers_public_positions WHERE slug=NEW.slug;
 END IF;
 IF TG_OP='INSERT' THEN action='created';
 ELSIF OLD.status IS DISTINCT FROM NEW.status THEN
  action=CASE NEW.status WHEN 'active' THEN CASE WHEN OLD.published_at IS NULL THEN 'published' ELSE 'reactivated' END WHEN 'on_hold' THEN 'paused' WHEN 'closed' THEN 'closed' WHEN 'archived' THEN 'archived' ELSE 'returned_to_draft' END;
 ELSE action='updated'; END IF;
 INSERT INTO public.careers_job_events(job_id,actor_user_id,event_type,previous_status,new_status)
 VALUES(NEW.id,NEW.updated_by,action,CASE WHEN TG_OP='UPDATE' THEN OLD.status END,NEW.status);
 RETURN NEW;
END $$;
REVOKE sync_careers_audit_writer FROM CURRENT_USER;

-- 3. The marker is permanent and narrowly usable. Invoker function: it reads nothing but the row and the caller's role.
CREATE FUNCTION public.careers_guard_acceptance_job() RETURNS trigger LANGUAGE plpgsql SET search_path = pg_catalog AS $$
DECLARE marked boolean := left(NEW.slug, 16) = 'acceptance-test-';
BEGIN
 IF TG_OP = 'UPDATE' AND (left(OLD.slug, 16) = 'acceptance-test-') IS DISTINCT FROM marked THEN RAISE EXCEPTION 'The acceptance-test marker of a vacancy is permanent'; END IF;
 IF marked THEN
  IF TG_OP = 'INSERT' AND current_user <> 'service_role' AND public.careers_role() IS DISTINCT FROM 'admin' THEN RAISE EXCEPTION 'Only an Admin may create an acceptance-test vacancy'; END IF;
  IF NEW.application_method <> 'native' OR NEW.client_id IS NOT NULL OR NEW.client_visibility <> 'confidential' THEN
   RAISE EXCEPTION 'An acceptance-test vacancy is native, confidential and has no client';
  END IF;
 END IF;
 RETURN NEW;
END $$;
REVOKE ALL ON FUNCTION public.careers_guard_acceptance_job() FROM PUBLIC, anon, authenticated;
CREATE TRIGGER careers_guard_acceptance_job BEFORE INSERT OR UPDATE ON public.careers_jobs FOR EACH ROW EXECUTE FUNCTION public.careers_guard_acceptance_job();

-- End state, checked before anything is committed.
DO $$ DECLARE f oid := 'public.careers_sync_public_and_audit()'::regprocedure; g oid := 'public.careers_guard_acceptance_job()'::regprocedure; BEGIN
 IF (SELECT pg_get_userbyid(proowner) FROM pg_proc WHERE oid = f) <> 'sync_careers_audit_writer' OR NOT (SELECT prosecdef FROM pg_proc WHERE oid = f)
    OR (SELECT proconfig::text FROM pg_proc WHERE oid = f) <> '{search_path=pg_catalog}' THEN RAISE EXCEPTION 'The publication function lost its owner or settings'; END IF;
 IF has_function_privilege('anon', f, 'EXECUTE') OR has_function_privilege('authenticated', f, 'EXECUTE') OR has_function_privilege('anon', g, 'EXECUTE') OR has_function_privilege('authenticated', g, 'EXECUTE')
    OR (SELECT prosecdef FROM pg_proc WHERE oid = g) THEN RAISE EXCEPTION 'Unexpected permissions on the Migration E functions'; END IF;
 IF EXISTS (SELECT 1 FROM pg_auth_members AS m WHERE m.roleid = 'sync_careers_audit_writer'::regrole AND m.member = current_user::regrole AND (m.inherit_option OR m.set_option)) THEN RAISE EXCEPTION 'The temporary role membership was not removed'; END IF;
 IF public.careers_native_applications_enabled() THEN RAISE EXCEPTION 'Native applications must stay switched off'; END IF;
 IF (SELECT string_agg(tgname, ',' ORDER BY tgname) FROM pg_trigger WHERE tgrelid = 'public.careers_jobs'::regclass AND NOT tgisinternal AND tgenabled = 'O') <> 'careers_guard_acceptance_job,careers_sync_public_and_audit,careers_validate_job' THEN RAISE EXCEPTION 'Unexpected triggers on careers_jobs'; END IF;
END $$;
COMMIT;
