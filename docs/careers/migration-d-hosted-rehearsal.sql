-- HOSTED ROLLBACK REHEARSAL of Migration D revision 1. PREPARED, NOT AUTHORIZED, NOT EXECUTED ON HOSTED.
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
 WITH t AS (SELECT c.oid, c.relname FROM pg_class c WHERE c.relnamespace='public'::regnamespace AND c.relkind='r' AND c.relname LIKE 'careers\_%')
 SELECT 'f public.'||p.proname||'('||pg_get_function_identity_arguments(p.oid)||') returns '||pg_get_function_result(p.oid)||' owner='||pg_get_userbyid(p.proowner)||' acl='||coalesce(p.proacl::text,'')||' definer='||p.prosecdef||' volatility='||p.provolatile::text||' config='||coalesce(p.proconfig::text,'')||' src='||md5(replace(p.prosrc, chr(13), '')) AS x
  FROM pg_proc p WHERE p.pronamespace='public'::regnamespace AND p.proname LIKE 'careers\_%'
 UNION ALL SELECT 't '||c.relname||' owner='||pg_get_userbyid(c.relowner)||' acl='||coalesce(c.relacl::text,'')||' rls='||c.relrowsecurity||' forced='||c.relforcerowsecurity FROM pg_class c WHERE c.oid IN (SELECT oid FROM t)
 UNION ALL SELECT 'c '||t.relname||' '||a.attname||' '||format_type(a.atttypid,a.atttypmod)||' notnull='||a.attnotnull||' acl='||coalesce(a.attacl::text,'')||' default='||coalesce(pg_get_expr(d.adbin,d.adrelid),'')
  FROM pg_attribute a JOIN t ON t.oid=a.attrelid LEFT JOIN pg_attrdef d ON d.adrelid=a.attrelid AND d.adnum=a.attnum WHERE a.attnum>0 AND NOT a.attisdropped
 UNION ALL SELECT 'p '||t.relname||' '||p.polname||' '||p.polcmd::text||' '||p.polpermissive||' '||p.polroles::regrole[]::text||' using='||coalesce(pg_get_expr(p.polqual,p.polrelid),'')||' check='||coalesce(pg_get_expr(p.polwithcheck,p.polrelid),'') FROM pg_policy p JOIN t ON t.oid=p.polrelid
 UNION ALL SELECT 'g '||t.relname||' '||g.tgname||' '||g.tgenabled::text||' '||pg_get_triggerdef(g.oid) FROM pg_trigger g JOIN t ON t.oid=g.tgrelid WHERE NOT g.tgisinternal
 UNION ALL SELECT 'k '||t.relname||' '||k.conname||' '||k.convalidated||' '||pg_get_constraintdef(k.oid) FROM pg_constraint k JOIN t ON t.oid=k.conrelid
 UNION ALL SELECT 'i '||t.relname||' '||i.indisvalid||' '||pg_get_indexdef(i.indexrelid) FROM pg_index i JOIN t ON t.oid=i.indrelid
 UNION ALL SELECT 'r '||r.rolname||' login='||r.rolcanlogin||' super='||r.rolsuper||' bypassrls='||r.rolbypassrls||' createrole='||r.rolcreaterole||' createdb='||r.rolcreatedb||' inherit='||r.rolinherit FROM pg_roles r WHERE r.rolname LIKE 'sync\_careers\_%' OR r.rolname IN ('anon','authenticated','service_role','authenticator','postgres')
 UNION ALL SELECT 'm '||m.roleid::regrole||' member='||m.member::regrole||' admin='||m.admin_option||' inherit='||m.inherit_option||' set='||m.set_option FROM pg_auth_members m
  WHERE m.roleid::regrole::text LIKE 'sync\_careers\_%' OR m.member::regrole::text LIKE 'sync\_careers\_%' OR m.roleid::regrole::text IN ('anon','authenticated','service_role')
 UNION ALL SELECT 'd '||d.defaclrole::regrole||' '||d.defaclnamespace::regnamespace||' '||d.defaclobjtype::text||' '||d.defaclacl::text FROM pg_default_acl d
 UNION ALL SELECT 'n public acl='||coalesce(n.nspacl::text,'') FROM pg_namespace n WHERE n.nspname='public'
$f$;
CREATE FUNCTION pg_temp.fp() RETURNS text LANGUAGE sql AS $f$ SELECT md5(string_agg(x, E'\n' ORDER BY x COLLATE "C"))||' ('||count(*)||' lines)' FROM pg_temp.fpl() AS x $f$;
CREATE TEMP TABLE fp_pre ON COMMIT DROP AS SELECT x FROM pg_temp.fpl() AS x;
INSERT INTO ids VALUES ('fp0', pg_temp.fp()), ('fpre', '77f8f9a1eee863f6b874319b590755c4 (609 lines)'), ('vac0', 'd298c7094a4ea8024297754a52a64c36'), ('sp', current_setting('search_path'));
-- Refuse to start on an unexpected state (nothing has been written yet).
DO $$ BEGIN
 IF EXISTS (SELECT 1 FROM public.careers_jobs WHERE slug LIKE 'rehearsal-%') THEN RAISE EXCEPTION 'REHEARSAL_NOT_STARTED a rehearsal vacancy already exists'; END IF;
 IF to_regprocedure('public.careers_record_document_checks(uuid,text,text,text,text,text)') IS NULL THEN RAISE EXCEPTION 'REHEARSAL_NOT_STARTED Migration C is not installed'; END IF;
 IF (SELECT position('Migration D' IN prosrc) FROM pg_proc WHERE oid = 'public.careers_guard_document()'::regprocedure) > 0 THEN RAISE EXCEPTION 'REHEARSAL_NOT_STARTED Migration D is already installed'; END IF;
 IF (SELECT v FROM ids WHERE k='fp0') <> (SELECT v FROM ids WHERE k='fpre') THEN RAISE EXCEPTION 'REHEARSAL_NOT_STARTED fingerprint % differs from the accepted baseline', (SELECT v FROM ids WHERE k='fp0'); END IF;
 IF (SELECT md5(coalesce(string_agg(to_jsonb(j)::text, '|' ORDER BY j.id), '')) FROM (SELECT id, reference, slug, title, status, application_url, published_at, expires_at, created_at, updated_at, updated_by FROM public.careers_jobs) j) <> (SELECT v FROM ids WHERE k='vac0') THEN
  RAISE EXCEPTION 'REHEARSAL_NOT_STARTED the existing vacancy differs from the accepted checksum'; END IF;
END $$;
-- ===== TEST HARNESS (temporary objects only). Helper functions are those of the Migration A rehearsal, unchanged. =====
INSERT INTO ids VALUES ('H', repeat('a',64)), ('U','update public.careers_application_documents set '), ('REL', $$bucket='careers-cv', released_at=now()$$),
 ('DI','insert into public.careers_application_documents(application_id,storage_path,original_filename,detected_type,size_bytes,sha256'),
 ('EV', $$select string_agg(event_type, ',' order by event_type) from public.careers_application_events where$$), ('CL', gen_random_uuid()::text);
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
-- Snapshot of the real records immediately before the migration, then one fictional draft vacancy for the fixtures.
INSERT INTO ids VALUES
 ('jobs0', (SELECT count(*)||' '||md5(coalesce(string_agg(to_jsonb(j)::text, '|' ORDER BY j.id), '')) FROM public.careers_jobs j)),
 ('ev0', (SELECT count(*)||' '||md5(coalesce(string_agg(to_jsonb(e)::text, '|' ORDER BY e.id), '')) FROM public.careers_job_events e)),
 ('cnt0', (SELECT concat_ws(',', (SELECT count(*) FROM public.careers_applications), (SELECT count(*) FROM public.careers_candidates), (SELECT count(*) FROM public.careers_application_documents),
   (SELECT count(*) FROM public.careers_application_events), (SELECT count(*) FROM public.careers_consents), (SELECT count(*) FROM public.careers_download_grants))));
SELECT set_config('r.t','setup',true);
-- ===== MIGRATION D REVISION 1, UNCHANGED EXCEPT THAT ITS OWN "BEGIN;" AND "COMMIT;" LINES ARE REMOVED =====
-- PROPOSAL ONLY: Migration D, revision 1 (atomic security results). NOT EXECUTED ON THE HOSTED DATABASE.
-- Submit through the Supabase migration tool only after explicit approval. One transaction; any failure undoes everything.
-- Replaces the body of 2 existing functions: careers_guard_document and careers_record_document_checks.
-- Owners, permissions, signatures, settings and triggers are untouched. No table, column, constraint, index, policy,
-- role, permission, bucket, schedule or extension is created or changed; no existing row is changed; native applications stay off.
-- The reuse period of a stored pair of results is written as interval '24 hours' in both functions and nowhere else.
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
-- ===== AFTER MIGRATION D =====
INSERT INTO ids VALUES ('fp1', pg_temp.fp());
SELECT pg_temp.info('FINGERPRINT BEFORE '||(SELECT v FROM ids WHERE k='fp0')||' AFTER MIGRATION D '||(SELECT v FROM ids WHERE k='fp1'));
SELECT pg_temp.sv('jo', 's', $q$insert into public.careers_jobs(slug,title,application_method) values('rehearsal-d-role','Fictional Role','external') returning id$q$);
-- rc: one call of the recording function; answer as "code inspection scan releasable".
CREATE FUNCTION pg_temp.rc(d text, i text, s text, ie text DEFAULT 'insp-1', se text DEFAULT 'scan-1', sha text DEFAULT repeat('d',64)) RETURNS text LANGUAGE sql AS $f$
 SELECT format($q$select concat_ws(' ', r->>'code', r->>'inspection_status', r->>'scan_status', r->>'releasable') from public.careers_record_document_checks('{%s}',%L,%L,%L,%L,%L) r$q$, d, sha, i, ie, s, se) $f$;
-- st: the stored state as inspection|scan|attempts|error code|released.
CREATE FUNCTION pg_temp.st(d text) RETURNS text LANGUAGE sql AS $f$
 SELECT format($q$select concat_ws('|', inspection_status, scan_status, scan_attempts, coalesce(scan_last_error_code,'-'), released_at is not null) from public.careers_application_documents where id='{%s}'$q$, d) $f$;
CREATE FUNCTION pg_temp.nd(k text, n int) RETURNS void LANGUAGE plpgsql AS $f$ BEGIN PERFORM pg_temp.app('a'||k, 'jo', 'Ana.Fictional@Example.invalid ', ',source', $x$,'manual'$x$); PERFORM pg_temp.doc(k, 'a'||k, n); END $f$;   -- application a<k> with document <k>
CREATE FUNCTION pg_temp.rq(k text) RETURNS void LANGUAGE sql AS $f$ SELECT pg_temp.x('s', format($q${U}scan_status='pending' where id='{%s}'$q$, k)) $f$;       -- the backend queues a failed scan again
CREATE FUNCTION pg_temp.evs(k text) RETURNS text LANGUAGE sql AS $f$ SELECT format($q${EV} application_id='{a%s}' and event_type like 'document_%%'$q$, k) $f$;
-- Rehearsal-only: rewrites the reuse period inside the two functions, as the migration owner, to make expiry testable
-- within one transaction. The original text is restored afterwards and the fingerprint compared. Rolled back with everything else.
CREATE FUNCTION pg_temp.period(v text) RETURNS void LANGUAGE plpgsql AS $f$
DECLARE f oid; BEGIN FOREACH f IN ARRAY ARRAY['public.careers_guard_document()'::regprocedure::oid, 'public.careers_record_document_checks(uuid,text,text,text,text,text)'::regprocedure::oid] LOOP
 EXECUTE regexp_replace(pg_get_functiondef(f), 'interval ''[0-9]+ (hours|seconds)''', 'interval '''||v||'''', 'g'); END LOOP; END $f$;
SELECT pg_temp.test('D00', $t$  -- structure: only the two function bodies changed; owners, permissions, settings, records and the switch are as before
 PERFORM pg_temp.c((SELECT v FROM ids WHERE k='fp0') = (SELECT v FROM ids WHERE k='fpre'), 'fingerprint before');
 PERFORM pg_temp.c(split_part((SELECT v FROM ids WHERE k='fp1'), ' ', 2) = split_part((SELECT v FROM ids WHERE k='fp0'), ' ', 2), 'number of fingerprint lines changed');
 PERFORM pg_temp.eq('p', $q$select count(*)||' '||count(*) filter (where x ~ '^f public\.careers_(guard_document\(\)|record_document_checks\()') from (select x from fp_pre except select x from pg_temp.fpl() x) q$q$, '2 2');
 PERFORM pg_temp.eq('p', $q$select string_agg(proname||':'||pg_get_userbyid(proowner)||':'||prosecdef||':'||proconfig::text||':'||(select count(*) from regexp_matches(prosrc, 'interval ''24 hours''', 'g')), ',' order by proname) from pg_proc where pronamespace='public'::regnamespace and proname in ('careers_guard_document','careers_record_document_checks')$q$,
  'careers_guard_document:postgres:false:{search_path=pg_catalog}:1,careers_record_document_checks:postgres:false:{search_path=pg_catalog}:2');
 PERFORM pg_temp.c((SELECT count(*)||' '||md5(coalesce(string_agg(to_jsonb(j)::text, '|' ORDER BY j.id), '')) FROM public.careers_jobs j WHERE slug NOT LIKE 'rehearsal-%') = (SELECT v FROM ids WHERE k='jobs0'), 'vacancies changed by the migration');
 PERFORM pg_temp.eq('p', $q$select count(*) from public.careers_application_documents$q$, split_part((SELECT v FROM ids WHERE k='cnt0'), ',', 3));
 PERFORM pg_temp.eq('p', 'select public.careers_native_applications_enabled()::text', 'false');
$t$);
SELECT pg_temp.test('D01', $t$  -- 1. passed + error, then rejected + clean: the lone "passed" is never stored, the rejection stands
 PERFORM pg_temp.nd('d1', 1);
 PERFORM pg_temp.eq('s', pg_temp.rc('d1', 'passed', 'error'), 'pending failed false');
 PERFORM pg_temp.eq('s', pg_temp.st('d1'), 'pending|failed|1|scanner_error|f');
 PERFORM pg_temp.f('s', $q${U}{REL} where id='{d1}'$q$, 'violates check constraint');
 PERFORM pg_temp.rq('d1');
 PERFORM pg_temp.eq('s', pg_temp.rc('d1', 'rejected', 'clean', 'insp-2', 'scan-2'), 'rejected clean false');
 PERFORM pg_temp.f('s', $q${U}{REL} where id='{d1}'$q$, 'violates check constraint');
 PERFORM pg_temp.eq('s', pg_temp.rc('d1', 'passed', 'clean', 'insp-3', 'scan-3'), 'rejected clean false');
 PERFORM pg_temp.eq('s', $q$select inspection_engine||'|'||scan_engine from public.careers_application_documents where id='{d1}'$q$, 'insp-2|scan-2');
$t$);
SELECT pg_temp.test('D02', $t$  -- 2. error + clean, then passed + infected: the lone "clean" is never stored, the infection stands
 PERFORM pg_temp.nd('d2', 2);
 PERFORM pg_temp.eq('s', pg_temp.rc('d2', 'error', 'clean'), 'pending failed false');
 PERFORM pg_temp.eq('s', pg_temp.st('d2'), 'pending|failed|1|incomplete_inspection|f');
 PERFORM pg_temp.rq('d2');
 PERFORM pg_temp.eq('s', pg_temp.rc('d2', 'passed', 'infected', 'insp-2', 'scan-2'), 'passed infected false');
 PERFORM pg_temp.f('s', $q${U}{REL} where id='{d2}'$q$, 'violates check constraint');
 PERFORM pg_temp.eq('s', pg_temp.rc('d2', 'passed', 'clean', 'insp-3', 'scan-3'), 'passed infected false');
 PERFORM pg_temp.eq('s', pg_temp.st('d2'), 'passed|infected|2|-|f');
$t$);
SELECT pg_temp.test('D03', $t$  -- 3. a stored, unreleased pair followed by a rejection or an infection: the negative result replaces the positive one
 PERFORM pg_temp.nd('d3', 3); PERFORM pg_temp.nd('d4', 4); PERFORM pg_temp.nd('d5', 5); PERFORM pg_temp.nd('d6', 6); PERFORM pg_temp.nd('d7', 7);
 PERFORM pg_temp.eq('s', pg_temp.rc('d3', 'passed', 'clean'), 'passed clean true');
 PERFORM pg_temp.eq('s', pg_temp.rc('d3', 'rejected', 'clean', 'insp-2', 'scan-2'), 'rejected clean false');
 PERFORM pg_temp.f('s', $q${U}{REL} where id='{d3}'$q$, 'violates check constraint');
 PERFORM pg_temp.eq('s', pg_temp.rc('d4', 'passed', 'clean'), 'passed clean true');
 PERFORM pg_temp.eq('s', pg_temp.rc('d4', 'passed', 'infected', 'insp-2', 'scan-2'), 'passed infected false');
 PERFORM pg_temp.f('s', $q${U}{REL} where id='{d4}'$q$, 'violates check constraint');
 PERFORM pg_temp.eq('s', pg_temp.rc('d5', 'passed', 'clean'), 'passed clean true');
 PERFORM pg_temp.eq('s', pg_temp.rc('d5', 'rejected', 'error', 'insp-2'), 'rejected clean false');           -- a negative result beside an incomplete one still counts
 PERFORM pg_temp.eq('s', pg_temp.rc('d6', 'passed', 'clean'), 'passed clean true');
 PERFORM pg_temp.eq('s', pg_temp.rc('d6', 'error', 'infected', 'insp-2', 'scan-2'), 'passed infected false');
 PERFORM pg_temp.eq('s', pg_temp.rc('d7', 'passed', 'clean'), 'passed clean true');
 PERFORM pg_temp.eq('s', pg_temp.rc('d7', 'error', 'error'), 'passed clean true');                            -- an incomplete later inspection says nothing about the document: the pair of the complete one stands, the attempt is counted
 PERFORM pg_temp.eq('s', pg_temp.st('d7'), 'passed|clean|2|-|f');
 PERFORM pg_temp.eq('s', pg_temp.rc('d7', 'rejected', 'infected', 'insp-3', 'scan-3'), 'rejected infected false');
 PERFORM pg_temp.eq('s', $q$select inspection_engine||'|'||scan_engine||'|'||(inspection_sha256=sha256)||(scan_sha256=sha256) from public.careers_application_documents where id='{d7}'$q$, 'insp-3|scan-3|truetrue');
$t$);
SELECT pg_temp.test('D04', $t$  -- 4. partial successes of different inspections never combine; a pair comes from one call only
 PERFORM pg_temp.nd('d8', 8);
 PERFORM pg_temp.eq('s', pg_temp.rc('d8', 'passed', 'error', 'insp-A', 'scan-A'), 'pending failed false'); PERFORM pg_temp.rq('d8');
 PERFORM pg_temp.eq('s', pg_temp.rc('d8', 'error', 'clean', 'insp-B', 'scan-B'), 'pending failed false'); PERFORM pg_temp.rq('d8');
 PERFORM pg_temp.eq('s', pg_temp.rc('d8', 'passed', 'error', 'insp-C', 'scan-C'), 'pending failed false');
 PERFORM pg_temp.eq('s', pg_temp.rc('d8', 'passed', 'clean', 'insp-D', 'scan-D'), 'pending failed false');   -- a failed scan that was not queued again accepts nothing
 PERFORM pg_temp.eq('s', pg_temp.st('d8'), 'pending|failed|3|scanner_error|f');
 PERFORM pg_temp.eq('s', $q$select coalesce(inspection_engine, scan_engine, inspection_sha256, scan_sha256, inspected_at::text, scanned_at::text, 'nothing stored') from public.careers_application_documents where id='{d8}'$q$, 'nothing stored');
 PERFORM pg_temp.rq('d8');
 PERFORM pg_temp.eq('s', pg_temp.rc('d8', 'passed', 'clean', 'insp-E', 'scan-E'), 'passed clean true');
 PERFORM pg_temp.eq('s', $q$select inspection_engine||'|'||scan_engine||'|'||(inspected_at = scanned_at)||'|'||scan_attempts from public.careers_application_documents where id='{d8}'$q$, 'insp-E|scan-E|true|4');
$t$);
SELECT pg_temp.test('D05', $t$  -- 5. a negative result never becomes positive again, by the function or by a direct backend write
 PERFORM pg_temp.f('s', $q${U}inspection_status='passed', inspection_engine='x', inspection_sha256=sha256 where id='{d1}'$q$, 'An inspection result is final');
 PERFORM pg_temp.f('s', $q${U}inspection_status='pending' where id='{d1}'$q$, 'An inspection result is final');
 PERFORM pg_temp.f('s', $q${U}inspection_engine='other' where id='{d1}'$q$, 'An inspection result is final');
 PERFORM pg_temp.f('s', $q${U}scan_status='clean', scan_engine='x', scan_sha256=sha256 where id='{d2}'$q$, 'A scan verdict is final');
 PERFORM pg_temp.f('s', $q${U}scan_status='pending' where id='{d2}'$q$, 'A scan verdict is final');
 PERFORM pg_temp.f('s', $q${U}scan_status='failed' where id='{d2}'$q$, 'A scan verdict is final');
 PERFORM pg_temp.f('s', $q${U}scanned_at=now() where id='{d2}'$q$, 'A scan verdict is final');
 PERFORM pg_temp.eq('s', pg_temp.rc('d7', 'passed', 'clean'), 'rejected infected false');
 PERFORM pg_temp.x('s', $q${U}scan_status='pending' where id='{d1}'$q$);                                       -- the "clean" beside a rejection may be withdrawn; the rejection stays
 PERFORM pg_temp.eq('s', pg_temp.rc('d1', 'passed', 'clean'), 'rejected clean false');
$t$);
SELECT pg_temp.test('D08', $t$  -- 8. a pair stored within the reuse period permits the release, as a separate step
 PERFORM pg_temp.nd('d9', 9);
 PERFORM pg_temp.eq('s', pg_temp.rc('d9', 'passed', 'clean'), 'passed clean true');
 PERFORM pg_temp.x('s', $q${U}{REL} where id='{d9}'$q$);
 PERFORM pg_temp.eq('s', $q$select concat_ws('|', inspection_status, scan_status, bucket, released_at >= greatest(inspected_at, scanned_at), released_at <= clock_timestamp()) from public.careers_application_documents where id='{d9}'$q$, 'passed|clean|careers-cv|t|t');
$t$);
-- Rehearsal-only: the reuse period becomes 2 seconds so that expiry can be observed in this transaction.
SELECT pg_temp.period('2 seconds');
SELECT pg_temp.test('D06', $t$  -- 6. [period shortened to 2 seconds for this test] an expired pair authorizes no release and is withdrawn
 PERFORM pg_temp.nd('d10', 10); PERFORM pg_temp.nd('d11', 11); PERFORM pg_temp.nd('d12', 12); PERFORM pg_temp.nd('d13', 13);
 PERFORM pg_temp.eq('s', pg_temp.rc('d10', 'passed', 'clean'), 'passed clean true'); PERFORM pg_temp.eq('s', pg_temp.rc('d11', 'passed', 'clean'), 'passed clean true');
 PERFORM pg_temp.eq('s', pg_temp.rc('d12', 'passed', 'clean'), 'passed clean true'); PERFORM pg_temp.eq('s', pg_temp.rc('d13', 'passed', 'clean'), 'passed clean true');
 PERFORM pg_sleep(2.3);
 PERFORM pg_temp.eq('s', 'select (now() < clock_timestamp() - interval ''2 seconds'')::text', 'true');        -- the transaction time has not moved; the real time has
 PERFORM pg_temp.f('s', $q${U}{REL} where id='{d10}'$q$, 'The stored results are too old to release this document');
 PERFORM pg_temp.f('s', $q${U}{REL} where id='{d11}'$q$, 'The stored results are too old to release this document');
 PERFORM pg_temp.eq('s', pg_temp.rc('d11', 'error', 'error'), 'pending failed false');                         -- an incomplete fresh inspection: the expired pair is gone, the attempt is counted
 PERFORM pg_temp.eq('s', pg_temp.st('d11'), 'pending|failed|2|scanner_error|f');
 PERFORM pg_temp.f('s', $q${U}{REL} where id='{d11}'$q$, 'violates check constraint');
 PERFORM pg_temp.eq('s', pg_temp.rc('d12', 'rejected', 'clean', 'insp-2', 'scan-2'), 'rejected clean false');
 PERFORM pg_temp.eq('s', pg_temp.rc('d13', 'passed', 'error', 'insp-2'), 'pending failed false');              -- half of a fresh inspection does not revive the expired pair
$t$);
SELECT pg_temp.test('D07', $t$  -- 7. [period shortened] an expired pair is replaced by a fresh pair of one new inspection, which then permits the release
 PERFORM pg_temp.eq('s', pg_temp.rc('d10', 'passed', 'clean', 'insp-2', 'scan-2'), 'passed clean true');
 PERFORM pg_temp.eq('s', $q$select concat_ws('|', inspection_engine, scan_engine, inspected_at = scanned_at, inspected_at > now() + interval '2 seconds', scan_attempts, coalesce(scan_last_error_code,'-')) from public.careers_application_documents where id='{d10}'$q$, 'insp-2|scan-2|t|t|2|-');
 PERFORM pg_temp.x('s', $q${U}{REL} where id='{d10}'$q$);
 PERFORM pg_temp.eq('s', pg_temp.st('d10'), 'passed|clean|2|-|t');
 PERFORM pg_temp.eq('s', pg_temp.evs('d10'), 'document_inspection_passed,document_inspection_passed,document_inspection_pending,document_received,document_released,document_scan_clean,document_scan_clean,document_scan_pending');
$t$);
SELECT pg_temp.period('24 hours');
SELECT pg_temp.test('D09', $t$  -- 9. every incomplete inspection counts; the ceiling of 12 holds; nothing resets or skips the counter
 DECLARE i int; BEGIN
 PERFORM pg_temp.nd('d14', 14); PERFORM pg_temp.nd('d15', 15); PERFORM pg_temp.nd('d16', 16);
 FOR i IN 1..3 LOOP PERFORM pg_temp.eq('s', pg_temp.rc('d15', 'error', 'clean'), 'pending failed false'); PERFORM pg_temp.rq('d15'); END LOOP;   -- before Migration D this state stopped counting
 PERFORM pg_temp.eq('s', pg_temp.st('d15'), 'pending|pending|3|incomplete_inspection|f');
 -- revision 1: 12 attempts, queued again after each of the first 11 only (queueing after the 12th is refused, see D17); two more calls do not move the counter
 FOR i IN 1..14 LOOP PERFORM pg_temp.eq('s', pg_temp.rc('d14', CASE WHEN i % 2 = 0 THEN 'passed' ELSE 'error' END, 'error'), 'pending failed false'); IF i < 12 THEN PERFORM pg_temp.rq('d14'); END IF; END LOOP;
 PERFORM pg_temp.eq('s', pg_temp.st('d14'), 'pending|failed|12|scanner_error|f');
 PERFORM pg_temp.f('s', $q${U}scan_attempts=0 where id='{d14}'$q$, 'Scan attempts cannot be reset');
 PERFORM pg_temp.f('s', $q${U}scan_attempts=13 where id='{d14}'$q$, 'violates check constraint');
 PERFORM pg_temp.f('s', $q${U}scan_status='clean', scan_engine='x', scan_sha256=sha256, inspection_status='passed', inspection_engine='x', inspection_sha256=sha256 where id='{d14}'$q$, 'A scan verdict is final');
 PERFORM pg_temp.eq('s', pg_temp.rc('d16', 'passed', 'clean'), 'passed clean true');
 PERFORM pg_temp.eq('s', pg_temp.rc('d16', 'error', 'error', 'insp-1', 'scan-1', repeat('e',64)), 'checksum_mismatch');   -- the stored file changed: the pair is withdrawn and the attempt counted
 PERFORM pg_temp.eq('s', pg_temp.st('d16'), 'pending|failed|2|checksum_mismatch|f');
 PERFORM pg_temp.eq('s', pg_temp.rc('d16', 'passed', 'clean', '', 'scan-1'), 'malformed_result');
 END;
$t$);
SELECT pg_temp.test('D10', $t$  -- 10. visitors and signed-in sessions can neither run the function nor write documents; direct backend writes obey the same rules
 DECLARE r text; BEGIN
 PERFORM pg_temp.nd('d17', 17); PERFORM pg_temp.nd('d18', 18);
 FOREACH r IN ARRAY ARRAY['n','a'] LOOP
  PERFORM pg_temp.f(r, pg_temp.rc('d17', 'passed', 'clean'), 'permission denied');
  PERFORM pg_temp.f(r, $q${U}scan_status='failed' where id='{d17}'$q$, 'permission denied');
  PERFORM pg_temp.f(r, $q${U}{REL} where id='{d9}'$q$, 'permission denied');
  PERFORM pg_temp.f(r, $q${DI}) values('{ad17}','44444444-4444-4444-8444-444444444490/55555555-5555-4555-8555-555555555590','cv.pdf','pdf',2048,repeat('d',64))$q$, 'permission denied');
  PERFORM pg_temp.f(r, $q$delete from public.careers_application_documents where id='{d17}'$q$, 'permission denied');
 END LOOP;
 PERFORM pg_temp.f('s', $q$delete from public.careers_application_documents where id='{d17}'$q$, 'permission denied');
 PERFORM pg_temp.f('s', $q${U}inspection_status='passed', inspection_engine='x', inspection_sha256=sha256 where id='{d17}'$q$, 'stored and withdrawn only together');
 PERFORM pg_temp.f('s', $q${U}scan_status='clean', scan_engine='x', scan_sha256=sha256 where id='{d17}'$q$, 'stored and withdrawn only together');
 PERFORM pg_temp.f('s', $q${U}inspection_status='passed', inspection_engine='x', inspection_sha256=sha256, scan_status='failed' where id='{d17}'$q$, 'stored and withdrawn only together');
 PERFORM pg_temp.f('s', $q${U}inspection_status='passed', inspection_engine='x', inspection_sha256=sha256, scan_status='clean', scan_engine='y', scan_sha256=sha256, {REL} where id='{d17}'$q$, 'released in a separate step');
 PERFORM pg_temp.f('s', $q${U}inspection_status='passed', inspection_engine='x', inspection_sha256=repeat('e',64), scan_status='clean', scan_engine='y', scan_sha256=sha256 where id='{d17}'$q$, 'careers_documents_inspection_checksum_check');
 PERFORM pg_temp.eq('s', pg_temp.rc('d18', 'passed', 'clean'), 'passed clean true');
 PERFORM pg_temp.f('s', $q${U}inspection_engine='other' where id='{d18}'$q$, 'An inspection result is final');
 PERFORM pg_temp.f('s', $q${U}inspected_at=now()+interval '1 day', scanned_at=now()+interval '1 day' where id='{d18}'$q$, 'An inspection result is final');   -- the result times cannot be moved to extend the reuse period
 PERFORM pg_temp.f('s', $q${U}scanned_at=now()+interval '1 day' where id='{d18}'$q$, 'A scan verdict is final');
 PERFORM pg_temp.f('s', $q${U}inspection_status='pending' where id='{d18}'$q$, 'stored and withdrawn only together');
 PERFORM pg_temp.f('s', $q${U}scan_status='pending' where id='{d18}'$q$, 'stored and withdrawn only together');
 PERFORM pg_temp.f('s', $q${U}scan_status='failed' where id='{d18}'$q$, 'stored and withdrawn only together');
 PERFORM pg_temp.eq('s', pg_temp.st('d18'), 'passed|clean|1|-|f');
 END;
$t$);
SELECT pg_temp.test('D11', $t$  -- 11. concurrent inspection, release and erasure
 PERFORM pg_temp.ne('simultaneous recording, release and erasure NOT EXECUTED: a rolled-back rehearsal is a single session (isolated database: passed with separate connections, tests/careers/hosted_d/concurrency.sh)');
 PERFORM pg_temp.eq('s', pg_temp.st('d18'), 'passed|clean|1|-|f');
$t$);
SELECT pg_temp.test('D12', $t$  -- 12. the history records every stored, replaced and withdrawn result, once, with the engine that produced it
 PERFORM pg_temp.eq('s', pg_temp.evs('d1'), 'document_inspection_rejected,document_received,document_scan_clean,document_scan_clean,document_scan_failed,document_scan_pending,document_scan_pending');
 PERFORM pg_temp.eq('s', pg_temp.evs('d2'), 'document_inspection_passed,document_received,document_scan_failed,document_scan_infected,document_scan_pending');
 PERFORM pg_temp.eq('s', pg_temp.evs('d3'), 'document_inspection_passed,document_inspection_rejected,document_received,document_scan_clean');
 PERFORM pg_temp.eq('s', pg_temp.evs('d4'), 'document_inspection_passed,document_received,document_scan_clean,document_scan_infected');
 PERFORM pg_temp.eq('s', pg_temp.evs('d9'), 'document_inspection_passed,document_received,document_released,document_scan_clean');
 PERFORM pg_temp.eq('s', pg_temp.evs('d16'), 'document_inspection_passed,document_inspection_pending,document_received,document_scan_clean,document_scan_failed,document_scan_pending');
 PERFORM pg_temp.eq('s', $q$select string_agg(event_type||'='||coalesce(detail->>'engine','none'), ',' order by created_at, event_type) from public.careers_application_events where application_id='{ad3}' and event_type like 'document_%' and event_type <> 'document_received'$q$,
  'document_inspection_passed=insp-1,document_inspection_rejected=insp-2,document_scan_clean=scan-1');
 PERFORM pg_temp.eq('s', $q$select count(*) filter (where detail->>'document_id' = '{d10}')||'/'||count(*) from public.careers_application_events where application_id='{ad10}'$q$, '8/9');
 PERFORM pg_temp.f('s', $q$update public.careers_application_events set event_type='document_scan_clean' where application_id='{ad3}' and event_type='document_inspection_rejected'$q$, 'permission denied');
 PERFORM pg_temp.f('s', $q$delete from public.careers_application_events where application_id='{ad3}'$q$, 'permission denied');
$t$);
SELECT pg_temp.test('D13', $t$  -- 13. separate operations with one transaction time cannot build a pair (this whole rehearsal is one transaction)
 PERFORM pg_temp.nd('d19', 19);
 PERFORM pg_temp.eq('s', pg_temp.rc('d19', 'passed', 'error'), 'pending failed false'); PERFORM pg_temp.rq('d19');
 PERFORM pg_temp.eq('s', pg_temp.rc('d19', 'error', 'clean'), 'pending failed false'); PERFORM pg_temp.rq('d19');
 PERFORM pg_temp.f('s', $q${U}inspection_status='passed', inspection_engine='x', inspection_sha256=sha256, inspected_at=now() where id='{d19}'$q$, 'stored and withdrawn only together');
 PERFORM pg_temp.f('s', $q${U}scan_status='clean', scan_engine='x', scan_sha256=sha256, scanned_at=now() where id='{d19}'$q$, 'stored and withdrawn only together');
 PERFORM pg_temp.eq('s', pg_temp.st('d19'), 'pending|pending|2|incomplete_inspection|f');
 PERFORM pg_temp.eq('s', $q$select (now() = transaction_timestamp() and now() = (select min(created_at) from public.careers_application_events where application_id='{ad19}'))::text$q$, 'true');
 PERFORM pg_temp.f('s', $q${U}{REL} where id='{d19}'$q$, 'violates check constraint');
$t$);
SELECT pg_temp.test('D14', $t$  -- 14. a released document keeps every protection: results, checksum, bucket and release are final; deletion and redaction rules unchanged
 PERFORM pg_temp.eq('s', pg_temp.rc('d9', 'rejected', 'infected', 'insp-9', 'scan-9'), 'passed clean false');
 PERFORM pg_temp.eq('s', pg_temp.rc('d9', 'error', 'error', 'insp-9', 'scan-9', repeat('e',64)), 'checksum_mismatch');
 PERFORM pg_temp.eq('s', pg_temp.st('d9'), 'passed|clean|1|-|t');
 PERFORM pg_temp.eq('s', $q$select inspection_engine||'|'||scan_engine from public.careers_application_documents where id='{d9}'$q$, 'insp-1|scan-1');
 PERFORM pg_temp.f('s', $q${U}inspection_status='pending', scan_status='pending' where id='{d9}'$q$, 'An inspection result is final');
 PERFORM pg_temp.f('s', $q${U}inspection_status='rejected' where id='{d9}'$q$, 'An inspection result is final');
 PERFORM pg_temp.f('s', $q${U}scan_status='infected' where id='{d9}'$q$, 'A scan verdict is final');
 PERFORM pg_temp.f('s', $q${U}scan_engine='other' where id='{d9}'$q$, 'A scan verdict is final');
 PERFORM pg_temp.f('s', $q${U}bucket='careers-cv-quarantine' where id='{d9}'$q$, 'A released document cannot return to quarantine');
 PERFORM pg_temp.f('s', $q${U}released_at=now() where id='{d9}'$q$, 'A release cannot be altered');
 PERFORM pg_temp.f('s', $q${U}sha256=repeat('e',64) where id='{d9}'$q$, 'Document identity is permanent');
 PERFORM pg_temp.f('s', $q${U}original_filename='[redacted]' where id='{d9}'$q$, 'can only be redacted after anonymization');
 PERFORM pg_temp.x('s', $q${U}deleted_at=now() where id='{d18}'$q$);                                           -- an unreleased pair, then deletion
 PERFORM pg_temp.f('s', $q${U}{REL} where id='{d18}'$q$, 'A deleted document cannot be released');
 PERFORM pg_temp.eq('s', pg_temp.rc('d18', 'passed', 'clean'), 'document_removed');
 PERFORM pg_temp.f('s', $q${U}deleted_at=null where id='{d18}'$q$, 'A deleted document stays deleted');
$t$);
SELECT pg_temp.test('D16', $t$  -- revision 1 (D-02): an infection found while the scan status is "failed" is stored, timestamped, audited and final
 PERFORM pg_temp.nd('d30', 30); PERFORM pg_temp.nd('d31', 31);
 PERFORM pg_temp.eq('s', pg_temp.rc('d30', 'passed', 'error'), 'pending failed false');
 PERFORM pg_temp.eq('s', pg_temp.rc('d30', 'passed', 'infected', 'insp-2', 'scan-2'), 'passed infected false');          -- 1. failed -> infected
 PERFORM pg_temp.eq('s', pg_temp.st('d30'), 'passed|infected|1|-|f');
 PERFORM pg_temp.eq('s', $q$select concat_ws('|', scan_engine, scan_sha256 = sha256, scanned_at is not null, scanned_at = inspected_at, scanned_at > now()) from public.careers_application_documents where id='{d30}'$q$, 'scan-2|t|t|t|t');
 PERFORM pg_temp.eq('s', pg_temp.evs('d30'), 'document_inspection_passed,document_received,document_scan_failed,document_scan_infected');
 PERFORM pg_temp.eq('s', $q$select detail->>'engine' from public.careers_application_events where application_id='{ad30}' and event_type='document_scan_infected'$q$, 'scan-2');
 PERFORM pg_temp.eq('s', pg_temp.rc('d30', 'passed', 'clean', 'insp-3', 'scan-3'), 'passed infected false');             -- 2. a later clean verdict changes nothing
 PERFORM pg_temp.eq('s', pg_temp.st('d30'), 'passed|infected|1|-|f');
 PERFORM pg_temp.f('s', $q${U}scan_status='clean', scan_engine='x' where id='{d30}'$q$, 'A scan verdict is final');
 PERFORM pg_temp.f('s', $q${U}scan_status='pending' where id='{d30}'$q$, 'A scan verdict is final');
 PERFORM pg_temp.f('s', $q${U}scan_status='failed' where id='{d30}'$q$, 'A scan verdict is final');
 PERFORM pg_temp.f('s', $q${U}{REL} where id='{d30}'$q$, 'violates check constraint');                                    -- 3. never released
 PERFORM pg_temp.eq('s', pg_temp.rc('d31', 'error', 'clean'), 'pending failed false');                                   -- infection beside an incomplete inspection
 PERFORM pg_temp.eq('s', pg_temp.rc('d31', 'error', 'infected', 'insp-2', 'scan-2'), 'pending infected false');
 PERFORM pg_temp.eq('s', pg_temp.st('d31'), 'pending|infected|2|-|f');
 PERFORM pg_temp.eq('s', pg_temp.rc('d31', 'passed', 'clean', 'insp-3', 'scan-3'), 'passed infected false');             -- "passed" beside the infection is stored as before; the infection stands
 PERFORM pg_temp.f('s', $q${U}{REL} where id='{d31}'$q$, 'violates check constraint');
 PERFORM pg_temp.f('s', $q${U}scan_status='clean', scan_engine='x', scan_sha256=sha256 where id='{d30}' or id='{d31}'$q$, 'A scan verdict is final');
$t$);
SELECT pg_temp.test('D17', $t$  -- revision 1 (D-03): after 12 counted attempts nothing is queued again and no new pair is stored; negatives stay recordable
 PERFORM pg_temp.nd('d32', 32); PERFORM pg_temp.nd('d33', 33); PERFORM pg_temp.nd('d34', 34); PERFORM pg_temp.nd('d35', 35); PERFORM pg_temp.nd('d36', 36);
 FOR i IN 1..11 LOOP                                                                                                      -- 7. below the ceiling: fail, queue again, as before
  PERFORM pg_temp.x('s', pg_temp.rc('d32', 'error', 'error')); PERFORM pg_temp.rq('d32');
  PERFORM pg_temp.x('s', pg_temp.rc('d33', 'error', 'error')); PERFORM pg_temp.rq('d33');
  PERFORM pg_temp.x('s', pg_temp.rc('d34', 'error', 'error')); PERFORM pg_temp.rq('d34');
  PERFORM pg_temp.x('s', pg_temp.rc('d35', 'error', 'error')); PERFORM pg_temp.rq('d35');
 END LOOP;
 PERFORM pg_temp.eq('s', pg_temp.st('d32'), 'pending|pending|11|scanner_error|f');
 PERFORM pg_temp.eq('s', pg_temp.rc('d32', 'error', 'error'), 'pending failed false');                                   -- the 12th attempt
 PERFORM pg_temp.eq('s', pg_temp.st('d32'), 'pending|failed|12|scanner_error|f');
 PERFORM pg_temp.f('s', $q${U}scan_status='pending' where id='{d32}'$q$, 'The attempt ceiling is reached');               -- 4. failed -> pending refused at 12
 PERFORM pg_temp.eq('s', pg_temp.rc('d32', 'passed', 'clean', 'insp-2', 'scan-2'), 'pending failed false');
 PERFORM pg_temp.eq('s', pg_temp.rc('d32', 'error', 'error'), 'pending failed false');
 PERFORM pg_temp.eq('s', pg_temp.st('d32'), 'pending|failed|12|scanner_error|f');                                         -- the counter stays at 12
 PERFORM pg_temp.f('s', $q${U}scan_attempts=11 where id='{d32}'$q$, 'Scan attempts cannot be reset');
 PERFORM pg_temp.eq('s', pg_temp.rc('d32', 'passed', 'infected', 'insp-3', 'scan-3'), 'passed infected false');           -- 6. an infection at the ceiling is recorded
 PERFORM pg_temp.eq('s', pg_temp.st('d32'), 'passed|infected|12|-|f');
 -- a pair stored by the 12th attempt itself is valid; once withdrawn, the document is pending at the ceiling
 PERFORM pg_temp.eq('s', pg_temp.rc('d33', 'passed', 'clean'), 'passed clean true');
 PERFORM pg_temp.eq('s', pg_temp.st('d33'), 'passed|clean|12|-|f');
 PERFORM pg_temp.x('s', $q${U}inspection_status='pending', scan_status='pending' where id='{d33}'$q$);
 PERFORM pg_temp.f('s', $q${U}inspection_status='passed', inspection_engine='x', inspection_sha256=sha256, scan_status='clean', scan_engine='x', scan_sha256=sha256 where id='{d33}'$q$, 'The attempt ceiling is reached');   -- 5. direct table update
 PERFORM pg_temp.eq('s', pg_temp.rc('d33', 'passed', 'clean', 'insp-2', 'scan-2'), 'pending failed false');               -- 5. direct call of the recording function
 PERFORM pg_temp.eq('s', pg_temp.st('d33'), 'pending|failed|12|attempts_exhausted|f');
 PERFORM pg_temp.f('s', $q${U}scan_status='pending' where id='{d33}'$q$, 'The attempt ceiling is reached');
 PERFORM pg_temp.f('s', $q${U}{REL} where id='{d33}'$q$, 'violates check constraint');
 PERFORM pg_temp.eq('s', pg_temp.rc('d33', 'rejected', 'error', 'insp-3', 'scan-3'), 'rejected failed false');            -- 6. a rejection at the ceiling is recorded
 PERFORM pg_temp.eq('s', pg_temp.rc('d33', 'rejected', 'infected', 'insp-4', 'scan-4'), 'rejected infected false');
 PERFORM pg_temp.eq('s', pg_temp.st('d33'), 'rejected|infected|12|-|f');
 -- pending at the ceiling: a rejection beside a clean scan, and an infection, are still stored
 PERFORM pg_temp.eq('s', pg_temp.rc('d34', 'passed', 'clean'), 'passed clean true');
 PERFORM pg_temp.x('s', $q${U}inspection_status='pending', scan_status='pending' where id='{d34}'$q$);
 PERFORM pg_temp.eq('s', pg_temp.rc('d34', 'rejected', 'clean', 'insp-2', 'scan-2'), 'rejected clean false');
 PERFORM pg_temp.f('s', $q${U}{REL} where id='{d34}'$q$, 'violates check constraint');
 -- 7. the pair of the 12th attempt is released like any other; one failure and a retry below the ceiling behave as before
 PERFORM pg_temp.eq('s', pg_temp.rc('d35', 'passed', 'clean'), 'passed clean true');
 PERFORM pg_temp.x('s', $q${U}{REL} where id='{d35}'$q$);
 PERFORM pg_temp.eq('s', pg_temp.st('d35'), 'passed|clean|12|-|t');
 PERFORM pg_temp.eq('s', pg_temp.rc('d36', 'passed', 'error'), 'pending failed false'); PERFORM pg_temp.rq('d36');
 PERFORM pg_temp.eq('s', pg_temp.rc('d36', 'passed', 'clean', 'insp-2', 'scan-2'), 'passed clean true');
 PERFORM pg_temp.x('s', $q${U}{REL} where id='{d36}'$q$);
 PERFORM pg_temp.eq('s', pg_temp.st('d36'), 'passed|clean|2|-|t');
$t$);
SELECT pg_temp.test('D15', $t$  -- end state: the original function text is back, structure as immediately after the migration, real records untouched
 PERFORM pg_temp.c(pg_temp.fp() = (SELECT v FROM ids WHERE k='fp1'), 'structure changed during the tests: '||pg_temp.fp());
 PERFORM pg_temp.c((SELECT md5(coalesce(string_agg(to_jsonb(j)::text, '|' ORDER BY j.id), '')) FROM (SELECT id, reference, slug, title, status, application_url, published_at, expires_at, created_at, updated_at, updated_by FROM public.careers_jobs WHERE slug NOT LIKE 'rehearsal-%') j) = (SELECT v FROM ids WHERE k='vac0'), 'the existing vacancy changed');
 PERFORM pg_temp.c((SELECT count(*)||' '||md5(coalesce(string_agg(to_jsonb(e)::text, '|' ORDER BY e.id), '')) FROM public.careers_job_events e WHERE e.job_id <> (SELECT v FROM ids WHERE k='jo')::uuid) = (SELECT v FROM ids WHERE k='ev0'), 'vacancy history changed');
 PERFORM pg_temp.eq('p', $q$select count(*) from public.careers_applications a join public.careers_jobs j on j.id=a.job_id where j.slug not like 'rehearsal-%'$q$, split_part((SELECT v FROM ids WHERE k='cnt0'), ',', 1));
 PERFORM pg_temp.eq('p', 'select public.careers_native_applications_enabled()::text', 'false');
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
