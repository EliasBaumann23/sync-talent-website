-- HOSTED ROLLBACK REHEARSAL of Migration F. PREPARED, NOT AUTHORIZED, NOT EXECUTED ON HOSTED.
-- Never commits: there is no COMMIT in this script, the last statement always raises REHEARSAL_RESULT, and a ROLLBACK
-- follows it. Fictional data only. Existing triggers and row security are never switched off. No sign-in identity is
-- created or needed: every test runs as the backend role, as a visitor, or as a signed-in session without a Careers role.
BEGIN;
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '120s';
CREATE TEMP TABLE res(i serial, t text, ok boolean, note text) ON COMMIT DROP;
CREATE TEMP TABLE ids(k text PRIMARY KEY, v text) ON COMMIT DROP;
-- Deterministic fingerprint: one line per object, function text with carriage returns removed, byte-order sorting.
CREATE FUNCTION pg_temp.fpl() RETURNS SETOF text LANGUAGE sql AS $f$
@@FINGERPRINT_LINES@@
$f$;
CREATE FUNCTION pg_temp.fp() RETURNS text LANGUAGE sql AS $f$ SELECT md5(string_agg(x, E'\n' ORDER BY x COLLATE "C"))||' ('||count(*)||' lines)' FROM pg_temp.fpl() AS x $f$;
CREATE TEMP TABLE fp_pre ON COMMIT DROP AS SELECT x FROM pg_temp.fpl() AS x;
INSERT INTO ids VALUES ('fp0', pg_temp.fp()), ('fpre', '@@FPRE@@'), ('vac0', '@@VACANCY@@'), ('sp', current_setting('search_path'));
-- Refuse to start on an unexpected state (nothing has been written yet).
DO $$ BEGIN
 IF EXISTS (SELECT 1 FROM public.careers_jobs WHERE slug LIKE 'rehearsal-%') THEN RAISE EXCEPTION 'REHEARSAL_NOT_STARTED a rehearsal vacancy already exists'; END IF;
 IF to_regprocedure('public.careers_record_document_checks(uuid,text,text,text,text,text)') IS NULL THEN RAISE EXCEPTION 'REHEARSAL_NOT_STARTED Migration C is not installed'; END IF;
 IF (SELECT position('Migration D' IN prosrc) FROM pg_proc WHERE oid = 'public.careers_guard_document()'::regprocedure) = 0 THEN RAISE EXCEPTION 'REHEARSAL_NOT_STARTED Migration D is not installed'; END IF;
 IF to_regprocedure('public.careers_guard_acceptance_job()') IS NULL THEN RAISE EXCEPTION 'REHEARSAL_NOT_STARTED Migration E is not installed'; END IF;
 IF to_regprocedure('public.careers_export_snapshot()') IS NOT NULL THEN RAISE EXCEPTION 'REHEARSAL_NOT_STARTED Migration F is already installed'; END IF;
 IF public.careers_native_applications_enabled() THEN RAISE EXCEPTION 'REHEARSAL_NOT_STARTED native applications are switched on'; END IF;
 IF EXISTS (SELECT 1 FROM public.careers_jobs WHERE left(slug,16) = 'acceptance-test-') THEN RAISE EXCEPTION 'REHEARSAL_NOT_STARTED an acceptance-test vacancy already exists'; END IF;
 IF (SELECT v FROM ids WHERE k='fp0') <> (SELECT v FROM ids WHERE k='fpre') THEN RAISE EXCEPTION 'REHEARSAL_NOT_STARTED fingerprint % differs from the accepted baseline', (SELECT v FROM ids WHERE k='fp0'); END IF;
 IF (SELECT md5(coalesce(string_agg(to_jsonb(j)::text, '|' ORDER BY j.id), '')) FROM (SELECT id, reference, slug, title, status, application_url, published_at, expires_at, created_at, updated_at, updated_by FROM public.careers_jobs) j) <> (SELECT v FROM ids WHERE k='vac0') THEN
  RAISE EXCEPTION 'REHEARSAL_NOT_STARTED the existing vacancy differs from the accepted checksum'; END IF;
END $$;
