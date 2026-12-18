-- HOSTED ROLLBACK REHEARSAL of Migration C revision 3. PREPARED, NOT AUTHORIZED, NOT EXECUTED ON HOSTED.
-- Never commits: there is no COMMIT in this script, the last statement always raises REHEARSAL_RESULT, and a ROLLBACK
-- follows it. Fictional data only. Existing triggers and row security are never switched off.
BEGIN;
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '170s';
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
INSERT INTO ids VALUES ('fp0', pg_temp.fp()), ('fpre', '797c01db22ed77be5be29cf5815090b2 (590 lines)'), ('vac0', 'd298c7094a4ea8024297754a52a64c36'), ('sp', current_setting('search_path')),
 ('A','92dc9e06-415a-4376-871a-ffe37acaf4c9'), ('E','c4365ed3-36bd-428f-b786-b47cd626ffa8'), ('O','6a0aafb2-71b8-4df8-b13c-fc82e950f042'), ('L','7e052dd2-8320-49b7-b8f7-b2cc048d7f5a');
-- Refuse to start on an unexpected state (nothing has been written yet).
DO $$ BEGIN
 IF (SELECT count(*) FROM auth.users u JOIN ids i ON i.v = u.id::text WHERE i.k IN ('A','E','O','L')) <> 4 THEN RAISE EXCEPTION 'REHEARSAL_NOT_STARTED the four temporary identities do not exist'; END IF;
 IF EXISTS (SELECT 1 FROM public.careers_admin_users r JOIN ids i ON i.v = r.user_id::text) THEN RAISE EXCEPTION 'REHEARSAL_NOT_STARTED a temporary identity already holds a Careers role'; END IF;
 IF EXISTS (SELECT 1 FROM public.careers_jobs WHERE slug LIKE 'rehearsal-%') THEN RAISE EXCEPTION 'REHEARSAL_NOT_STARTED a rehearsal vacancy already exists'; END IF;
 IF NOT EXISTS (SELECT 1 FROM pg_attribute WHERE attrelid='public.careers_jobs'::regclass AND attname='application_method') THEN RAISE EXCEPTION 'REHEARSAL_NOT_STARTED Migration B is not installed'; END IF;
 IF EXISTS (SELECT 1 FROM pg_attribute WHERE attrelid='public.careers_upload_intents'::regclass AND attname='token_sha256') THEN RAISE EXCEPTION 'REHEARSAL_NOT_STARTED Migration C is already installed'; END IF;
 IF (SELECT v FROM ids WHERE k='fp0') <> (SELECT v FROM ids WHERE k='fpre') THEN RAISE EXCEPTION 'REHEARSAL_NOT_STARTED fingerprint % differs from the accepted baseline', (SELECT v FROM ids WHERE k='fp0'); END IF;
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
 PERFORM pg_temp.x('s', format($q${U}inspection_status='passed', inspection_engine='pdf-structure-v1', inspection_sha256=sha256 where id='{%s_d}'$q$, k));
 PERFORM pg_temp.x('s', format($q${U}scan_status='clean', scan_engine='clamav', scan_sha256=sha256 where id='{%s_d}'$q$, k));
 PERFORM pg_temp.x('s', format($q${U}{REL} where id='{%s_d}'$q$, k));
END $f$;
CREATE FUNCTION pg_temp.gq(d text, a text, uid text, tok text, life text DEFAULT '60 seconds') RETURNS text LANGUAGE sql AS $f$
 SELECT format($q$insert into public.careers_download_grants(document_id,application_id,actor_user_id,token_sha256,expires_at) values('{%s}','{%s}','{%s}',repeat('%s',64),now()+interval '%s') returning id$q$, d, a, uid, tok, life) $f$;
CREATE FUNCTION pg_temp.use(g text) RETURNS text LANGUAGE sql AS $f$ SELECT format($q$update public.careers_download_grants set used_at=now() where id='{%s}' returning id$q$, g) $f$;
-- Rehearsal-only switch: replaces the body of the native-applications switch as the migration owner. Rolled back with everything else.
CREATE FUNCTION pg_temp.sw(turn_on boolean) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN EXECUTE format('CREATE OR REPLACE FUNCTION public.careers_native_applications_enabled() RETURNS boolean LANGUAGE sql STABLE SET search_path = pg_catalog AS $s$%s SELECT %s%s$s$', chr(10), CASE WHEN turn_on THEN 'true' ELSE 'false' END, chr(10)); END $f$;
SELECT set_config('r.t','setup',true);
SELECT pg_temp.x('p', $q$insert into public.careers_admin_users(user_id,role) values ('{A}','admin'),('{E}','editor'),('{L}','editor')$q$);
SELECT pg_temp.sv('C', 'aA', $q$insert into public.careers_clients(id,name,website,internal_notes) values ('{CL}','Secret Client','https://secret.example','Private note') returning id$q$);
-- Snapshot of the real records immediately before the migration.
INSERT INTO ids VALUES
 ('jobs0', (SELECT count(*)||' '||md5(coalesce(string_agg(to_jsonb(j)::text, '|' ORDER BY j.id), '')) FROM public.careers_jobs j)),
 ('ev0', (SELECT count(*)||' '||md5(coalesce(string_agg(to_jsonb(e)::text, '|' ORDER BY e.id), '')) FROM public.careers_job_events e)),
 ('vac1', (SELECT md5(coalesce(string_agg(to_jsonb(j)::text, '|' ORDER BY j.id), '')) FROM (SELECT id, reference, slug, title, status, application_url, published_at, expires_at, created_at, updated_at, updated_by FROM public.careers_jobs) j)),
 ('cnt0', (SELECT concat_ws(',', (SELECT count(*) FROM public.careers_applications), (SELECT count(*) FROM public.careers_candidates), (SELECT count(*) FROM public.careers_application_documents),
   (SELECT count(*) FROM public.careers_consents), (SELECT count(*) FROM public.careers_privacy_notices), (SELECT count(*) FROM public.careers_upload_intents), (SELECT count(*) FROM public.careers_download_grants))));
-- ===== MIGRATION C REVISION 3, UNCHANGED EXCEPT THAT ITS OWN "BEGIN;" AND "COMMIT;" LINES ARE REMOVED =====
-- PROPOSAL ONLY: Migration C, revision 3 (application security hardening). NOT EXECUTED ON THE HOSTED DATABASE.
-- Submit through the Supabase migration tool only after explicit approval. One transaction; any failure undoes everything.
-- Adds: 4 columns, 2 constraints, 1 restricted NOLOGIN role, 5 functions, 1 trigger, 4 policies, 2 backend column permissions.
-- Replaces the body of 6 existing functions (owners, permissions, signatures and triggers untouched).
-- Removes: one staff column permission and one staff policy (direct use of a download grant).
-- No table, index, bucket, schedule or extension is created; no existing row is changed; native applications stay off.
-- Revision 2 (independent review C-R01 to C-R06): passages marked "R2". Revision 3 (C-R07, C-R08): passages marked "R3".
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
-- ===== MIGRATION C WITH NATIVE APPLICATIONS SWITCHED OFF (the real state) =====
INSERT INTO ids VALUES ('fp1', pg_temp.fp()), ('TK', repeat('t',40)), ('TH', encode(sha256(convert_to(repeat('t',40),'UTF8')),'hex')),
 ('F', '{"filename":"cv.pdf","size_bytes":2048,"sha256":"'||repeat('c',64)||'"}');
SELECT pg_temp.info('FINGERPRINT BEFORE '||(SELECT v FROM ids WHERE k='fp0')||' AFTER MIGRATION C '||(SELECT v FROM ids WHERE k='fp1'));
SELECT pg_temp.test('C01', $t$  -- baseline, real records untouched, structure and permissions as designed
 DECLARE fn text; BEGIN
 PERFORM pg_temp.c((SELECT v FROM ids WHERE k='fp0') = (SELECT v FROM ids WHERE k='fpre'), 'fingerprint before');
 PERFORM pg_temp.c((SELECT v FROM ids WHERE k='vac1') = (SELECT v FROM ids WHERE k='vac0'), 'vacancy checksum before '||(SELECT v FROM ids WHERE k='vac1'));
 PERFORM pg_temp.c((SELECT count(*)||' '||md5(coalesce(string_agg(to_jsonb(j)::text, '|' ORDER BY j.id), '')) FROM public.careers_jobs j) = (SELECT v FROM ids WHERE k='jobs0'), 'vacancies changed by the migration');
 PERFORM pg_temp.c((SELECT count(*)||' '||md5(coalesce(string_agg(to_jsonb(e)::text, '|' ORDER BY e.id), '')) FROM public.careers_job_events e) = (SELECT v FROM ids WHERE k='ev0'), 'vacancy history changed');
 PERFORM pg_temp.eq('p', $q$select concat_ws(',', (SELECT count(*) FROM public.careers_applications), (SELECT count(*) FROM public.careers_candidates), (SELECT count(*) FROM public.careers_application_documents),
   (SELECT count(*) FROM public.careers_consents), (SELECT count(*) FROM public.careers_privacy_notices), (SELECT count(*) FROM public.careers_upload_intents), (SELECT count(*) FROM public.careers_download_grants))$q$, (SELECT v FROM ids WHERE k='cnt0'));
 PERFORM pg_temp.eq('p', 'select public.careers_native_applications_enabled()::text', 'false');
 -- fingerprint lines: everything that existed and was not meant to change is identical
 PERFORM pg_temp.eq('p', $q$select count(*) from (select x from fp_pre except select x from pg_temp.fpl() x) q where x !~ '^(f public\.careers_(validate_application|validate_candidate|stamp_staff_row|guard_document|guard_download_grant|block_change|role|actor)\(|c careers_(application_documents|applications|download_grants) |c careers_(application_events|consents) candidate_id |p careers_download_grants careers_grants_use_own |m |n public )'$q$, '0');
 PERFORM pg_temp.eq('p', $q$select string_agg(rolname||':'||rolcanlogin||rolsuper||rolbypassrls||rolinherit||rolcreaterole, ',') from pg_roles where rolname='sync_careers_grant_consumer'$q$, 'sync_careers_grant_consumer:falsefalsefalsefalsefalse');
 FOREACH fn IN ARRAY ARRAY[$q$public.careers_upload_intent_open('x','{TH}','15 minutes',5,5)$q$, $q$public.careers_submit_application(gen_random_uuid(),'{TH}','{}','{}')$q$, $q$public.careers_record_document_checks(gen_random_uuid(),'{H}','passed','e','clean','e')$q$] LOOP
  PERFORM pg_temp.f('n', 'select '||fn, 'permission denied'); PERFORM pg_temp.f('aA', 'select '||fn, 'permission denied'); PERFORM pg_temp.f('aO', 'select '||fn, 'permission denied'); END LOOP;
 PERFORM pg_temp.f('n', $q$select public.careers_use_download_grant('{TK}')$q$, 'permission denied'); PERFORM pg_temp.f('s', $q$select public.careers_use_download_grant('{TK}')$q$, 'permission denied');
 PERFORM pg_temp.f('aA', 'select token_sha256 from public.careers_upload_intents', 'permission denied');
 PERFORM pg_temp.f('aA', 'select inspection_sha256 from public.careers_application_documents', 'permission denied'); PERFORM pg_temp.f('aA', 'select scan_sha256 from public.careers_application_documents', 'permission denied');
 PERFORM pg_temp.f('aA', 'select sha256, storage_path from public.careers_application_documents', 'permission denied');
 END;
$t$);
SELECT pg_temp.test('C02', $t$  -- while native applications are off nothing can be opened, submitted or published
 PERFORM pg_temp.eq('s', $q$select public.careers_upload_intent_open('rehearsal-none','{TH}','15 minutes',5,5)->>'code'$q$, 'disabled');
 PERFORM pg_temp.x('aA', $q$insert into public.careers_jobs(slug,title,location_display,summary,about_opportunity,mandate,responsibilities,candidate_profile,opportunity_offers,public_company_description) values('rehearsal-c-off','Fictional Role','Mexico','S','A','M','R','P','O','D')$q$);
 PERFORM pg_temp.f('aA', $q$update public.careers_jobs set status='active' where slug='rehearsal-c-off'$q$, 'Native applications are not available yet');
 PERFORM pg_temp.sv('joff', 'p', $q$select id from public.careers_jobs where slug='rehearsal-c-off'$q$);
 PERFORM pg_temp.sv('ioff', 's', $q$insert into public.careers_upload_intents(job_id,storage_path,idempotency_key,expires_at,token_sha256) values('{joff}',gen_random_uuid()||'/'||gen_random_uuid(),gen_random_uuid(),now()+interval '10 minutes','{TH}') returning id$q$);
 PERFORM pg_temp.eq('s', $q$select public.careers_submit_application('{ioff}','{TH}','{"language":"en"}','{F}')->>'code'$q$, 'disabled');
 PERFORM pg_temp.eq('s', 'select count(*) from public.careers_applications', '0');
$t$);
-- ===== SIMULATED ENABLEMENT, REHEARSAL ONLY =====
-- Everything below needs native applications switched on. The rehearsal does this as the migration owner, the only route
-- that exists, and it is rolled back with everything else. In production this is a later, separately approved migration.
SELECT set_config('r.t','setup',true);
SELECT pg_temp.sw(true);
-- Shared fixtures of the Migration A tests: the same three fictional vacancies, now native (they receive web applications).
CREATE FUNCTION pg_temp.mj(slug text) RETURNS void LANGUAGE sql AS $f$
 SELECT pg_temp.x('aA', format($q$insert into public.careers_jobs(slug,title,client_id,location_display,summary,about_opportunity,mandate,responsibilities,candidate_profile,opportunity_offers,public_company_description,application_method,application_url,public_company_name,public_company_website,public_company_logo_url,salary_min,salary_max,salary_currency,salary_period,salary_notes)
 values('rehearsal-%s','Industrial Leader','{CL}','Mexico','Public summary','Context','Mandate','Responsibilities','Profile','Offers','Industrial company','external','https://example.com/apply','Secret Client','https://secret.example','https://secret.example/logo.png',100,200,'MXN','MONTH','Hidden note')$q$, slug)) $f$;
DO $$ DECLARE s text; BEGIN
 FOREACH s IN ARRAY ARRAY['open','closed','draft'] LOOP
  PERFORM pg_temp.x('aA', format($q$insert into public.careers_jobs(slug,title,location_display,summary,about_opportunity,mandate,responsibilities,candidate_profile,opportunity_offers,public_company_description) values('rehearsal-%s-role','Fictional Role','Mexico','S','A','M','R','P','O','D')$q$, s));
  IF s <> 'draft' THEN PERFORM pg_temp.x('aA', format($q$update public.careers_jobs set status='active' where slug='rehearsal-%s-role'$q$, s)); END IF;
  PERFORM pg_temp.sv('j'||left(s,1), 'p', format($q$select id from public.careers_jobs where slug='rehearsal-%s-role'$q$, s));
 END LOOP;
 PERFORM pg_temp.x('aA', $q$update public.careers_jobs set status='closed' where id='{jc}'$q$);
 PERFORM pg_temp.sv('N', 'aA', $q$insert into public.careers_privacy_notices(version,language,effective_from,content_sha256,public_url) values('test-1','en',now(),repeat('b',64),'https://example.com/privacy') returning id$q$);
END $$;
-- ===== MIGRATION A TESTS 01-42, EXISTING CAREERS TESTS E01-E12 AND HOSTED CHECKS X1-X3, UNCHANGED =====
-- ===== MIGRATION C TESTS WITH NATIVE APPLICATIONS SWITCHED ON (simulated) =====
-- Helpers. An attempt's token is forty identical letters; only its SHA-256 is stored, as in production.
CREATE FUNCTION pg_temp.th(ch text) RETURNS text LANGUAGE sql AS $f$ SELECT encode(sha256(convert_to(repeat(ch,40),'UTF8')),'hex') $f$;
CREATE FUNCTION pg_temp.op(k text, slug text DEFAULT 'rehearsal-open-role') RETURNS void LANGUAGE sql AS $f$
 SELECT pg_temp.sv(k, 's', format($q$select public.careers_upload_intent_open(%L,'{TH}','15 minutes',500,2000)->>'attempt_id'$q$, slug)) $f$;
CREATE FUNCTION pg_temp.pay(over text DEFAULT '{}') RETURNS text LANGUAGE sql AS $f$
 SELECT quote_literal((jsonb_build_object('first_name','Ana','last_name','Ficticia','email','Ana.C@Example.invalid','phone','+52 55 0000 0000','location','Puebla','position','Plant Manager',
  'language','en','notice_id','{N}','recruitment_consent',true,'talent_pool_consent',false) || over::jsonb)::text) $f$;
CREATE FUNCTION pg_temp.sq(k text, over text DEFAULT '{}', file text DEFAULT '{F}', tok text DEFAULT '{TH}') RETURNS text LANGUAGE sql AS $f$
 SELECT format($q$select coalesce(r->>'code', r->>'reference')||case when r->>'replayed'='true' then ' replayed' else '' end from public.careers_submit_application('{%s}',%L,%s::jsonb,%L::jsonb) r$q$, k, tok, pg_temp.pay(over), file) $f$;
CREATE FUNCTION pg_temp.cn() RETURNS text LANGUAGE sql AS $f$ SELECT pg_temp.v('p', $q$select concat_ws(',', (select count(*) from public.careers_applications), (select count(*) from public.careers_candidates),
 (select count(*) from public.careers_application_documents), (select count(*) from public.careers_consents), (select count(*) from public.careers_application_events))$q$) $f$;
CREATE FUNCTION pg_temp.gq2(d text, a text, uid text, ch text, life text DEFAULT '60 seconds') RETURNS text LANGUAGE sql AS $f$
 SELECT format($q$insert into public.careers_download_grants(document_id,application_id,actor_user_id,token_sha256,expires_at) values('{%s}','{%s}','{%s}','%s',now()+interval '%s') returning id$q$, d, a, uid, pg_temp.th(ch), life) $f$;
CREATE FUNCTION pg_temp.ug(ch text) RETURNS text LANGUAGE sql AS $f$ SELECT format($q$select coalesce(r->>'grant_id','refused') from public.careers_use_download_grant(repeat('%s',40)) r$q$, ch) $f$;
CREATE FUNCTION pg_temp.rc(d text, sha text, i text, s text, ie text DEFAULT 'pdf-structure-v1', se text DEFAULT 'clamav-1.5') RETURNS text LANGUAGE sql AS $f$
 SELECT format($q$select concat_ws(' ', r->>'code', r->>'inspection_status', r->>'scan_status', r->>'releasable') from public.careers_record_document_checks('{%s}',%L,%L,%L,%L,%L) r$q$, d, sha, i, ie, s, se) $f$;
CREATE FUNCTION pg_temp.er(k text, col text DEFAULT 'application_id', scope text DEFAULT 'anonymized') RETURNS void LANGUAGE sql AS $f$
 SELECT pg_temp.x('s', format($q$insert into public.careers_erasure_log(%s,scope,reason) values('{%s}',%L,'data_request')$q$, col, k, scope)) $f$;

SELECT pg_temp.test('C03', $t$  -- opening a submission attempt: eligible vacancies only, server-chosen location, caps
 DECLARE s text; BEGIN
 PERFORM pg_temp.rx('s', $q$select r->>'storage_path' from public.careers_upload_intent_open('rehearsal-open-role','{TH}','15 minutes',500,2000) r$q$, '^[0-9a-f-]{36}/[0-9a-f-]{36}$');
 PERFORM pg_temp.x('aA', $q$insert into public.careers_jobs(slug,title,location_display,summary,about_opportunity,mandate,responsibilities,candidate_profile,opportunity_offers,public_company_description,application_method,application_url) values('rehearsal-c-ext','Fictional Role','Mexico','S','A','M','R','P','O','D','external','https://example.com/apply')$q$);
 PERFORM pg_temp.x('aA', $q$update public.careers_jobs set status='active' where slug='rehearsal-c-ext'$q$);
 FOREACH s IN ARRAY ARRAY['rehearsal-c-ext','rehearsal-closed-role','rehearsal-draft-role','rehearsal-c-off','rehearsal-unknown',''] LOOP  -- external active, closed, draft, draft, unknown
  PERFORM pg_temp.eq('s', format($q$select public.careers_upload_intent_open(%L,'{TH}','15 minutes',500,2000)->>'code'$q$, s), 'closed'); END LOOP;
 PERFORM pg_temp.f('s', $q$select public.careers_upload_intent_open('rehearsal-open-role','short','15 minutes',5,5)$q$, 'Invalid submission attempt parameters');
 PERFORM pg_temp.f('s', $q$select public.careers_upload_intent_open('rehearsal-open-role','{TH}','3 hours',5,5)$q$, 'Invalid submission attempt parameters');
 PERFORM pg_temp.f('s', $q$select public.careers_upload_intent_open('rehearsal-open-role','{TH}','15 minutes',0,5)$q$, 'Invalid submission attempt parameters');
 -- caps on unfinished uploads (one already open for this vacancy from the first line)
 PERFORM pg_temp.eq('s', $q$select public.careers_upload_intent_open('rehearsal-open-role','{TH}','15 minutes',2,2000)->>'ok'$q$, 'true');
 PERFORM pg_temp.eq('s', $q$select public.careers_upload_intent_open('rehearsal-open-role','{TH}','15 minutes',2,2000)->>'code'$q$, 'busy');
 PERFORM pg_temp.eq('s', $q$select public.careers_upload_intent_open('rehearsal-open-role','{TH}','15 minutes',500,2)->>'code'$q$, 'busy');
 PERFORM pg_temp.eq('s', $q$select count(*)||' '||count(distinct storage_path)||' '||count(distinct idempotency_key)||' '||bool_and(consumed_at is null and expires_at > now() and expires_at <= clock_timestamp()+interval '15 minutes') from public.careers_upload_intents where job_id='{jo}'$q$, '2 2 2 true');
 FOREACH s IN ARRAY ARRAY['aA','aE','aO','n'] LOOP PERFORM pg_temp.f(s, 'select * from public.careers_upload_intents', 'permission denied'); END LOOP;
 END;
$t$);
SELECT pg_temp.test('C04', $t$  -- a valid fictional application: everything is written together
 DECLARE c0 text := pg_temp.cn(); BEGIN PERFORM pg_temp.op('i');
 PERFORM pg_temp.sv('ref', 's', pg_temp.sq('i'));
 PERFORM pg_temp.c((SELECT v FROM ids WHERE k='ref') ~ '^APP-[0-9]{4}-[0-9A-F]{10}$', 'reference '||(SELECT v FROM ids WHERE k='ref'));
 PERFORM pg_temp.sv('a', 's', $q$select id from public.careers_applications where reference='{ref}'$q$);
 PERFORM pg_temp.eq('s', $q$select concat_ws('|', status, match_status, source, language, submitted_email_normalized, (candidate_id is not null), (matched_candidate_id is null), (repeat_of is null), job_id) from public.careers_applications where id='{a}'$q$, 'new|new|web_form|en|ana.c@example.invalid|t|t|t|{jo}');
 PERFORM pg_temp.eq('s', $q$select concat_ws('|', c.first_name, c.email_normalized, c.talent_pool, c.identity_verified, c.source) from public.careers_candidates c join public.careers_applications a on a.candidate_id=c.id where a.id='{a}'$q$, 'Ana|ana.c@example.invalid|f|f|application');
 PERFORM pg_temp.eq('s', $q$select concat_ws('|', d.bucket, d.inspection_status, d.scan_status, d.size_bytes, d.original_filename, (d.sha256=repeat('c',64)), (d.storage_path=i.storage_path), (d.released_at is null)) from public.careers_application_documents d, public.careers_upload_intents i where d.application_id='{a}' and i.id='{i}'$q$, 'careers-cv-quarantine|pending|pending|2048|cv.pdf|t|t|t');
 PERFORM pg_temp.eq('s', $q$select string_agg(purpose||':'||action||':'||provenance||':'||language||':'||(notice_id='{N}')||':'||(candidate_id is not null), ',' order by purpose) from public.careers_consents where application_id='{a}'$q$, 'recruitment:granted:web_form:en:true:true,talent_pool:declined:web_form:en:true:true');
 PERFORM pg_temp.eq('s', $q$select (consumed_at is not null and payload_sha256 is not null)::text from public.careers_upload_intents where id='{i}'$q$, 'true');
 PERFORM pg_temp.eq('s', $q${EV} application_id='{a}'$q$, 'consent_declined,consent_granted,document_received,submitted');
 PERFORM pg_temp.c(pg_temp.cn() <> c0, 'nothing written');
 -- optional consent given: recorded separately, and only then is the person in the talent pool
 PERFORM pg_temp.op('i2'); PERFORM pg_temp.sv('ref2', 's', pg_temp.sq('i2', '{"email":"pool@example.invalid","talent_pool_consent":true,"language":"en"}'));
 PERFORM pg_temp.eq('s', $q$select string_agg(o.purpose||':'||o.action, ',' order by o.purpose)||'|'||bool_and(c.talent_pool) from public.careers_consents o join public.careers_applications a on a.id=o.application_id join public.careers_candidates c on c.id=a.candidate_id where a.reference='{ref2}'$q$, 'recruitment:granted,talent_pool:granted|true');
 END;
$t$);
SELECT pg_temp.test('C05', $t$  -- every refusal writes nothing at all
 DECLARE c0 text; cv text[]; BEGIN PERFORM pg_temp.op('i'); c0 := pg_temp.cn();
 FOREACH cv SLICE 1 IN ARRAY ARRAY[
  ['{"notice_id":"00000000-0000-4000-8000-000000000000"}','notice_changed'], ['{"notice_id":null}','notice_changed'], ['{"language":"es"}','notice_unavailable'], ['{"language":"fr"}','invalid'],
  ['{"recruitment_consent":false}','consent_required'], ['{"recruitment_consent":"true"}','consent_required'], ['{"recruitment_consent":null}','consent_required'],
  ['{"talent_pool_consent":null}','invalid'], ['{"talent_pool_consent":"yes"}','invalid'],
  ['{"first_name":"  "}','invalid'], ['{"last_name":null}','invalid'], ['{"email":"not-an-email"}','invalid'], ['{"email":"a b@example.invalid"}','invalid'], ['{"phone":""}','invalid'],
  ['{"location":""}','invalid'], ['{"position":null}','invalid'], ['{"first_name":{"x":1}}','invalid'], ['{"comments":["x"]}','invalid']] LOOP
  PERFORM pg_temp.eq('s', pg_temp.sq('i', cv[1]), cv[2]); END LOOP;
 PERFORM pg_temp.eq('s', pg_temp.sq('i', format('{"first_name":"%s"}', repeat('a',101))), 'invalid');
 PERFORM pg_temp.eq('s', pg_temp.sq('i', format('{"position":"%s"}', repeat('a',161))), 'invalid');
 PERFORM pg_temp.eq('s', pg_temp.sq('i', format('{"comments":"%s"}', repeat('a',4001))), 'invalid');
 FOREACH cv SLICE 1 IN ARRAY ARRAY[['{"filename":"cv.pdf","size_bytes":0,"sha256":"{H}"}'], ['{"filename":"cv.pdf","size_bytes":10485761,"sha256":"{H}"}'], ['{"filename":"cv.pdf","size_bytes":2048,"sha256":"abc"}'],
  ['{"filename":"","size_bytes":2048,"sha256":"{H}"}'], ['{"size_bytes":2048,"sha256":"{H}"}'], ['{"filename":"cv.pdf","size_bytes":"2048","sha256":"{H}"}'], ['null'], ['[]']] LOOP
  PERFORM pg_temp.eq('s', pg_temp.sq('i', '{}', cv[1]), 'cv_invalid'); END LOOP;
 PERFORM pg_temp.eq('s', pg_temp.sq('i', '{}', '{F}', pg_temp.th('z')), 'attempt_unknown');                       -- right attempt, wrong token
 PERFORM pg_temp.eq('s', $q$select public.careers_submit_application(gen_random_uuid(),'{TH}','{"language":"en"}','{F}')->>'code'$q$, 'attempt_unknown');
 PERFORM pg_temp.eq('s', $q$select public.careers_submit_application('{i}','{TH}','[]','{F}')->>'code'$q$, 'invalid');
 PERFORM pg_temp.c(pg_temp.cn() = c0, 'a refusal wrote something: '||pg_temp.cn()||' vs '||c0);
 PERFORM pg_temp.eq('s', $q$select (consumed_at is null)::text from public.careers_upload_intents where id='{i}'$q$, 'true');
 PERFORM pg_temp.x('s', $q$update public.careers_upload_intents set expires_at=now()-interval '1 second' where id='{i}'$q$);
 PERFORM pg_temp.eq('s', pg_temp.sq('i'), 'attempt_expired');
 PERFORM pg_temp.op('ir'); PERFORM pg_temp.x('s', $q$update public.careers_upload_intents set removed_at=now() where id='{ir}'$q$);
 PERFORM pg_temp.eq('s', pg_temp.sq('ir'), 'attempt_expired');
 PERFORM pg_temp.c(pg_temp.cn() = c0, 'an expired attempt wrote something');
 END;
$t$);
SELECT pg_temp.test('C06', $t$  -- repeated and duplicate submissions
 DECLARE c1 text; BEGIN PERFORM pg_temp.op('i');
 PERFORM pg_temp.sv('ref', 's', pg_temp.sq('i', '{"email":"dup@example.invalid"}')); c1 := pg_temp.cn();
 PERFORM pg_temp.eq('s', pg_temp.sq('i', '{"email":"dup@example.invalid"}'), '{ref} replayed');                       -- double click, browser retry, lost response
 PERFORM pg_temp.eq('s', pg_temp.sq('i', '{"email":"dup@example.invalid"}', 'null'), '{ref} replayed');               -- retry after the file has moved on
 PERFORM pg_temp.eq('s', pg_temp.sq('i', '{"email":"other@example.invalid"}'), 'conflict');                           -- same attempt, different details
 PERFORM pg_temp.eq('s', pg_temp.sq('i', '{"email":"dup@example.invalid","comments":"changed"}'), 'conflict');
 PERFORM pg_temp.eq('s', pg_temp.sq('i', '{"email":"dup@example.invalid"}', '{F}', pg_temp.th('z')), 'attempt_unknown'); -- a finished attempt reveals nothing without its token
 PERFORM pg_temp.c(pg_temp.cn() = c1, 'a retry wrote something');
 -- a separate, deliberate second application by the same email: accepted, flagged, never merged or overwritten
 PERFORM pg_temp.op('j'); PERFORM pg_temp.sv('ref2', 's', pg_temp.sq('j', '{"email":" DUP@example.invalid ","first_name":"Someone","last_name":"Else","phone":"+1 000 000 0000"}'));
 PERFORM pg_temp.c((SELECT v FROM ids WHERE k='ref2') ~ '^APP-' AND (SELECT v FROM ids WHERE k='ref2') <> (SELECT v FROM ids WHERE k='ref'), 'second application '||(SELECT v FROM ids WHERE k='ref2'));
 PERFORM pg_temp.eq('s', $q$select concat_ws('|', b.match_status, (b.candidate_id is null), (b.matched_candidate_id = a.candidate_id), (b.repeat_of = a.id), b.submitted_first_name) from public.careers_applications b, public.careers_applications a where b.reference='{ref2}' and a.reference='{ref}'$q$, 'suggested|t|t|t|Someone');
 PERFORM pg_temp.eq('s', $q$select count(*)||' '||string_agg(first_name||' '||phone, ',') from public.careers_candidates where email_normalized='dup@example.invalid'$q$, '1 Ana +52 55 0000 0000');
 PERFORM pg_temp.eq('s', $q$select string_agg(o.purpose||':'||o.action||':'||(o.candidate_id is null), ',' order by o.purpose) from public.careers_consents o join public.careers_applications b on b.id=o.application_id where b.reference='{ref2}'$q$, 'recruitment:granted:true,talent_pool:declined:true');
 PERFORM pg_temp.ne('two simultaneous finalizations of one attempt and of one email NOT EXECUTED: a rolled-back rehearsal is a single session (isolated database: passed with separate connections)');
 END;
$t$);
SELECT pg_temp.test('C07', $t$  -- a failure in the middle undoes the whole application
 DECLARE c0 text; BEGIN PERFORM pg_temp.app('o'); PERFORM pg_temp.op('i'); c0 := pg_temp.cn();
 -- another document already occupies this attempt's storage location: the document step fails after candidate and application were written
 PERFORM pg_temp.x('s', $q${DI}) select '{o}', storage_path,'cv.pdf','pdf',10,repeat('e',64) from public.careers_upload_intents where id='{i}'$q$); c0 := pg_temp.cn();
 PERFORM pg_temp.f('s', pg_temp.sq('i', '{"email":"partial@example.invalid"}'), 'duplicate key');
 PERFORM pg_temp.c(pg_temp.cn() = c0, 'partial records left behind: '||pg_temp.cn()||' vs '||c0);
 PERFORM pg_temp.eq('s', $q$select count(*) from public.careers_candidates where email_normalized='partial@example.invalid'$q$, '0');
 PERFORM pg_temp.eq('s', $q$select (consumed_at is null)::text from public.careers_upload_intents where id='{i}'$q$, 'true');
 END;
$t$);
SELECT pg_temp.test('C08', $t$  -- the vacancy is checked again at finalization
 DECLARE c0 text; BEGIN
 PERFORM pg_temp.x('aA', $q$insert into public.careers_jobs(slug,title,location_display,summary,about_opportunity,mandate,responsibilities,candidate_profile,opportunity_offers,public_company_description) values('rehearsal-c-closing','Fictional Role','Mexico','S','A','M','R','P','O','D')$q$);
 PERFORM pg_temp.x('aA', $q$update public.careers_jobs set status='active' where slug='rehearsal-c-closing'$q$);
 PERFORM pg_temp.op('i', 'rehearsal-c-closing'); PERFORM pg_temp.op('i2', 'rehearsal-c-closing'); PERFORM pg_temp.op('i3', 'rehearsal-c-closing'); PERFORM pg_temp.op('i4', 'rehearsal-c-closing'); c0 := pg_temp.cn();
 PERFORM pg_temp.sw(false); PERFORM pg_temp.eq('s', pg_temp.sq('i'), 'disabled'); PERFORM pg_temp.sw(true);        -- switched off during the upload
 PERFORM pg_temp.x('aA', $q$update public.careers_jobs set status='on_hold' where slug='rehearsal-c-closing'$q$);
 PERFORM pg_temp.eq('s', pg_temp.sq('i'), 'closed');                                                                 -- paused during the upload
 PERFORM pg_temp.x('aA', $q$update public.careers_jobs set status='active' where slug='rehearsal-c-closing'$q$);
 PERFORM pg_temp.x('aA', $q$update public.careers_jobs set application_method='external', application_url='https://example.com/apply' where slug='rehearsal-c-closing'$q$);
 PERFORM pg_temp.eq('s', pg_temp.sq('i2'), 'closed');                                                                -- changed to an external application during the upload
 PERFORM pg_temp.x('aA', $q$update public.careers_jobs set application_url=null, application_method='native' where slug='rehearsal-c-closing'$q$);
 PERFORM pg_temp.x('aA', $q$update public.careers_jobs set status='closed' where slug='rehearsal-c-closing'$q$);
 PERFORM pg_temp.eq('s', pg_temp.sq('i3'), 'closed');                                                                -- closed during the upload
 PERFORM pg_temp.c(pg_temp.cn() = c0, 'a refused finalization wrote something');
 PERFORM pg_temp.ne('vacancy expiring during the upload NOT EXECUTED: an expiry only passes as time passes and existing triggers are not switched off (isolated database: passed in real time); same limitation as 06 and B17');
 END;
$t$);
SELECT pg_temp.test('C09', $t$  -- anonymized applications: one-way, complete, and closed to every later write
 DECLARE cv text[]; r text; BEGIN PERFORM pg_temp.rel('a', 60); PERFORM pg_temp.cand('oc', 'other.person@example.invalid');
 PERFORM pg_temp.x('s', $q$update public.careers_applications set comments='Fictional comment', submitted_phone='+52 55 1111 1111', submitted_location='Puebla', submitted_position='Role', submitted_linkedin_url='https://www.linkedin.com/in/fictional' where id='{a}'$q$);
 PERFORM pg_temp.sv('n', 'aE', $q$insert into public.careers_application_notes(application_id,body) values('{a}','Fictional note') returning id$q$);
 PERFORM pg_temp.f('s', $q$update public.careers_applications set anonymized_at=now() where id='{a}'$q$, 'Anonymization requires a recorded erasure');
 PERFORM pg_temp.er('a', 'application_id', 'documents_deleted');
 PERFORM pg_temp.f('s', $q$update public.careers_applications set anonymized_at=now() where id='{a}'$q$, 'Anonymization requires a recorded erasure');
 PERFORM pg_temp.f('aA', $q$update public.careers_applications set anonymized_at=now() where id='{a}'$q$, 'permission denied');
 PERFORM pg_temp.er('a'); PERFORM pg_temp.x('s', $q${U}deleted_at=now() where id='{a_d}'$q$);                            -- revision 2: the file goes first (C16)
 PERFORM pg_temp.x('s', $q$update public.careers_applications set anonymized_at=now()-interval '1 year' where id='{a}'$q$);   -- the caller removes nothing itself
 PERFORM pg_temp.eq('s', $q$select concat_ws('|', (anonymized_at=now()), coalesce(submitted_first_name, submitted_last_name, submitted_email, submitted_email_normalized, submitted_phone, submitted_location, submitted_position, submitted_linkedin_url, comments, '<all empty>')) from public.careers_applications where id='{a}'$q$, 't|<all empty>');
 FOREACH cv SLICE 1 IN ARRAY ARRAY[['submitted_first_name',$q$'Ana'$q$],['submitted_last_name',$q$'F'$q$],['submitted_email',$q$'ana@example.invalid'$q$],['submitted_phone',$q$'1'$q$],['submitted_location',$q$'x'$q$],
  ['submitted_position',$q$'x'$q$],['submitted_linkedin_url',$q$'https://x'$q$],['comments',$q$'x'$q$],['anonymized_at','null'],['anonymized_at',$q$now()-interval '1 day'$q$],['candidate_id',$q$'{oc}'$q$],['matched_candidate_id',$q$'{oc}'$q$]] LOOP
  PERFORM pg_temp.f('s', format($q$update public.careers_applications set %s=%s where id='{a}'$q$, cv[1], cv[2]), 'cannot regain personal information');
  PERFORM pg_temp.f('p', format($q$update public.careers_applications set %s=%s where id='{a}'$q$, cv[1], cv[2]), ''); END LOOP;
 PERFORM pg_temp.x('s', $q$update public.careers_applications set retention_until=now() where id='{a}'$q$);                  -- non-personal housekeeping still possible
 FOREACH r IN ARRAY ARRAY['aA','aE'] LOOP
  PERFORM pg_temp.f(r, $q$insert into public.careers_application_notes(application_id,body) values('{a}','Ana Ficticia, ana@example.invalid')$q$, 'Notes cannot be added to an anonymized application');
  PERFORM pg_temp.f(r, $q$update public.careers_applications set status='in_review' where id='{a}'$q$, 'Anonymized applications cannot be changed'); END LOOP;
 PERFORM pg_temp.f('s', $q$insert into public.careers_consents(application_id,purpose,action,notice_id,language) values('{a}','talent_pool','granted','{N}','en')$q$, 'Consent cannot be recorded for an anonymized record');
 PERFORM pg_temp.x('aA', $q$insert into public.careers_consents(application_id,purpose,action,notice_id,language,provenance) values('{a}','recruitment','withdrawn','{N}','en','staff_recorded')$q$);
 PERFORM pg_temp.f('s', $q${DI}) values('{a}','66666666-6666-4666-8666-666666666661/77777777-7777-4777-8777-777777777761','ana-ficticia-cv.pdf','pdf',10,repeat('d',64))$q$, 'cannot be added to an anonymized application');
 PERFORM pg_temp.f('s', pg_temp.gq2('a_d','a','E','q'), 'Only a clean, released document');
 PERFORM pg_temp.f('s', $q${U}original_filename='ana-ficticia.pdf' where id='{a_d}'$q$, 'can only be redacted after anonymization');
 PERFORM pg_temp.x('s', $q${U}original_filename='[redacted]', deleted_at=now() where id='{a_d}'$q$);
 PERFORM pg_temp.f('s', $q${U}original_filename='cv.pdf' where id='{a_d}'$q$, 'can only be redacted after anonymization');
 PERFORM pg_temp.app('b'); PERFORM pg_temp.doc('b_d', 'b', 61);
 PERFORM pg_temp.f('s', $q${U}original_filename='[redacted]' where id='{b_d}'$q$, 'can only be redacted after anonymization');  -- not anonymized: the name is permanent
 PERFORM pg_temp.x('s', $q${U}inspection_status='passed', inspection_engine='pdf-structure-v1', inspection_sha256=sha256, scan_status='clean', scan_engine='clamav', scan_sha256=sha256 where id='{b_d}'$q$);
 PERFORM pg_temp.er('b'); PERFORM pg_temp.f('s', $q$update public.careers_applications set anonymized_at=now() where id='{b}'$q$, 'only after its documents are deleted');  -- revision 2: a releasable file cannot outlive its application
 PERFORM pg_temp.eq('s', $q${EV} application_id='{a}' and event_type in ('anonymized','consent_withdrawn','document_deleted')$q$, 'anonymized,consent_withdrawn,document_deleted');
 END;
$t$);
SELECT pg_temp.test('C10', $t$  -- anonymized candidates, and the note redaction that belongs to an erasure
 DECLARE cv text[]; red text := $q$update public.careers_application_notes set body='%s' where id='{n}'$q$; BEGIN
 PERFORM pg_temp.cand('g', 'gone@example.invalid'); PERFORM pg_temp.cand('tg', 'target@example.invalid');
 PERFORM pg_temp.x('aA', $q$update public.careers_candidates set current_location='Puebla', current_position='Role', linkedin_url='https://www.linkedin.com/in/x', talent_pool=true, retention_exception_note='Ana asked by phone' where id='{g}'$q$);
 PERFORM pg_temp.f('s', $q$update public.careers_candidates set anonymized_at=now() where id='{g}'$q$, 'Anonymization requires a recorded erasure');
 PERFORM pg_temp.f('aA', $q$update public.careers_candidates set anonymized_at=now() where id='{g}'$q$, 'permission denied');
 PERFORM pg_temp.er('g', 'candidate_id');
 PERFORM pg_temp.x('s', $q$update public.careers_candidates set anonymized_at=now() where id='{g}'$q$);
 PERFORM pg_temp.eq('s', $q$select concat_ws('|', (anonymized_at=now()), talent_pool, coalesce(first_name, last_name, email, email_normalized, phone, phone_normalized, current_location, current_position, linkedin_url, retention_exception_note, '<all empty>')) from public.careers_candidates where id='{g}'$q$, 't|f|<all empty>');
 FOREACH cv SLICE 1 IN ARRAY ARRAY[['first_name',$q$'Ana'$q$],['last_name',$q$'F'$q$],['email',$q$'ana@example.invalid'$q$],['phone',$q$'1'$q$],['current_location',$q$'x'$q$],['current_position',$q$'x'$q$],
  ['linkedin_url',$q$'https://x'$q$],['retention_exception_note',$q$'x'$q$],['talent_pool','true'],['anonymized_at','null'],['merged_into',$q$'{tg}'$q$],['identity_verified','true']] LOOP
  PERFORM pg_temp.f('s', format($q$update public.careers_candidates set %s=%s where id='{g}'$q$, cv[1], cv[2]), 'cannot regain personal information');
  PERFORM pg_temp.f('aA', format($q$update public.careers_candidates set %s=%s where id='{g}'$q$, cv[1], cv[2]), ''); END LOOP;
 PERFORM pg_temp.f('s', $q$insert into public.careers_applications(job_id,candidate_id,submitted_first_name) values('{jo}','{g}','Ana')$q$, 'cannot be linked to an anonymized or merged candidate');
 PERFORM pg_temp.f('s', $q$insert into public.careers_applications(job_id,matched_candidate_id,match_status,submitted_first_name) values('{jo}','{g}','suggested','Ana')$q$, 'cannot be linked to an anonymized or merged candidate');
 PERFORM pg_temp.f('s', $q$insert into public.careers_consents(candidate_id,purpose,action,notice_id,language) values('{g}','talent_pool','granted','{N}','en')$q$, 'Consent cannot be recorded for an anonymized record');
 PERFORM pg_temp.f('aA', $q$update public.careers_candidates set merged_into='{g}' where id='{tg}'$q$, 'only into an active, unmerged candidate');
 PERFORM pg_temp.eq('s', $q${EV} candidate_id='{g}' and event_type<>'candidate_created'$q$, 'candidate_anonymized,candidate_updated,candidate_updated');
 PERFORM pg_temp.eq('s', $q$select (lower(string_agg(detail::text, ' ')) ~ 'example\.invalid|ana|ficticia|phone,|puebla')::text from public.careers_application_events where candidate_id='{g}'$q$, 'false');
 -- note redaction: only the fixed marker, only by the backend, only after the erasure was recorded and the application anonymized
 PERFORM pg_temp.app('a'); PERFORM pg_temp.sv('n', 'aE', $q$insert into public.careers_application_notes(application_id,body) values('{a}','Fictional private remark about Ana') returning id$q$);
 PERFORM pg_temp.f('s', format(red, '[redacted]'), 'append-only'); PERFORM pg_temp.er('a', 'application_id', 'full');
 PERFORM pg_temp.f('s', format(red, '[redacted]'), 'append-only');                                                  -- recorded but not yet anonymized
 PERFORM pg_temp.x('s', $q$update public.careers_applications set anonymized_at=now() where id='{a}'$q$);
 PERFORM pg_temp.f('s', format(red, 'rewritten by the backend'), 'append-only'); PERFORM pg_temp.f('aA', format(red, '[redacted]'), 'permission denied'); PERFORM pg_temp.f('p', format(red, 'x'), 'append-only');
 PERFORM pg_temp.f('s', format(red, '[redacted]'), 'append-only');                                                  -- revision 2: already redacted by the anonymization itself
 PERFORM pg_temp.eq('s', $q$select body||'|'||author_user_id from public.careers_application_notes where id='{n}'$q$, '[redacted]|{E}');
 PERFORM pg_temp.eq('s', $q${EV} application_id='{a}' and event_type like 'note_%'$q$, 'note_added,note_redacted');
 PERFORM pg_temp.eq('s', $q$select (lower(string_agg(detail::text, ' ')) like '%remark%')::text from public.careers_application_events where application_id='{a}'$q$, 'false');
 END;
$t$);
SELECT pg_temp.test('C11', $t$  -- candidate links can never form a loop
 PERFORM pg_temp.cand('ca', 'a@example.invalid'); PERFORM pg_temp.cand('cb', 'b@example.invalid'); PERFORM pg_temp.cand('cc', 'c@example.invalid'); PERFORM pg_temp.cand('cd', 'd@example.invalid');
 PERFORM pg_temp.f('aA', $q$update public.careers_candidates set merged_into='{ca}' where id='{ca}'$q$, '');
 PERFORM pg_temp.f('aA', $q$update public.careers_candidates set merged_into=gen_random_uuid() where id='{ca}'$q$, 'only into an active, unmerged candidate');
 PERFORM pg_temp.eq('aE', $q$with u as (update public.careers_candidates set merged_into='{cb}' where id='{ca}' returning 1) select count(*) from u$q$, '0');
 PERFORM pg_temp.x('aA', $q$update public.careers_candidates set merged_into='{cb}' where id='{ca}'$q$);
 PERFORM pg_temp.f('aA', $q$update public.careers_candidates set merged_into='{ca}' where id='{cb}'$q$, 'only into an active, unmerged candidate');          -- two-step loop
 PERFORM pg_temp.f('aA', $q$update public.careers_candidates set merged_into='{cc}' where id='{cb}'$q$, 'others were merged into cannot itself be merged'); -- chain
 PERFORM pg_temp.f('aA', $q$update public.careers_candidates set merged_into='{ca}' where id='{cc}'$q$, 'only into an active, unmerged candidate');          -- into a merged record
 PERFORM pg_temp.f('s', $q$update public.careers_candidates set merged_into='{ca}' where id='{cb}'$q$, 'only into an active, unmerged candidate');           -- the backend is bound too
 PERFORM pg_temp.x('aA', $q$update public.careers_candidates set merged_into='{cb}' where id='{cc}'$q$);
 PERFORM pg_temp.f('aA', $q$update public.careers_candidates set merged_into='{cd}' where id='{cb}'$q$, 'others were merged into cannot itself be merged'); -- three-step loop attempt
 PERFORM pg_temp.f('s', $q$insert into public.careers_applications(job_id,candidate_id,submitted_first_name) values('{jo}','{ca}','Ana')$q$, 'cannot be linked to an anonymized or merged candidate');
 PERFORM pg_temp.sv('a', 's', $q$insert into public.careers_applications(job_id,matched_candidate_id,match_status,submitted_first_name) values('{jo}','{cd}','suggested','Ana') returning id$q$);
 PERFORM pg_temp.x('aA', $q$update public.careers_candidates set merged_into='{cb}' where id='{cd}'$q$);
 PERFORM pg_temp.f('aA', $q$update public.careers_applications set candidate_id='{cd}', match_status='confirmed' where id='{a}'$q$, 'cannot be linked to an anonymized or merged candidate');                    -- the suggestion has since been merged away
 PERFORM pg_temp.eq('s', $q$select count(*) from public.careers_candidates c where c.merged_into is not null and exists (select 1 from public.careers_candidates t where t.id=c.merged_into and t.merged_into is not null)$q$, '0');
 PERFORM pg_temp.ne('two opposite merges at the same moment NOT EXECUTED: single session (isolated database: passed with separate connections)');
$t$);
SELECT pg_temp.test('C12', $t$  -- download grants: no direct write; use only with the secret token, by the same active staff member, once
 DECLARE r text; BEGIN PERFORM pg_temp.rel('a', 62);
 PERFORM pg_temp.sv('g', 's', pg_temp.gq2('a_d','a','E','g'));
 FOREACH r IN ARRAY ARRAY['aE','aA','aO','s','n'] LOOP PERFORM pg_temp.f(r, $q$update public.careers_download_grants set used_at=now() where id='{g}'$q$, 'permission denied'); END LOOP;
 PERFORM pg_temp.f('aE', $q$update public.careers_download_grants set expires_at=now()+interval '1 day' where id='{g}'$q$, 'permission denied');
 PERFORM pg_temp.f('aE', $q$delete from public.careers_download_grants where id='{g}'$q$, 'permission denied');
 PERFORM pg_temp.f('aE', 'select token_sha256 from public.careers_download_grants', 'permission denied');
 PERFORM pg_temp.eq('aE', pg_temp.ug('x'), 'refused');                                       -- wrong token
 PERFORM pg_temp.eq('aE', $q$select coalesce(r->>'grant_id','refused') from public.careers_use_download_grant('{g}') r$q$, 'refused');   -- the grant's id is not its token
 PERFORM pg_temp.eq('aE', $q$select coalesce(r->>'grant_id','refused') from public.careers_use_download_grant(null) r$q$, 'refused');
 PERFORM pg_temp.eq('aA', pg_temp.ug('g'), 'refused');                                       -- another staff member, even an Admin, with the right token
 PERFORM pg_temp.eq('aO', pg_temp.ug('g'), 'refused');                                       -- a signed-in account without a Careers role
 PERFORM pg_temp.f('n', pg_temp.ug('g'), 'permission denied'); PERFORM pg_temp.f('s', pg_temp.ug('g'), 'permission denied'); PERFORM pg_temp.f('sE', pg_temp.ug('g'), 'permission denied');
 PERFORM pg_temp.eq('s', $q$select (used_at is null)::text from public.careers_download_grants where id='{g}'$q$, 'true');
 PERFORM pg_temp.eq('aE', $q$select concat_ws('|', r->>'ok', r->>'grant_id', r->>'document_id', r->>'application_id', (r ? 'storage_path')) from public.careers_use_download_grant(repeat('g',40)) r$q$, 'true|{g}|{a_d}|{a}|f');
 PERFORM pg_temp.eq('s', $q$select string_agg(event_type||':'||actor_user_id, ',' order by event_type) from public.careers_application_events where application_id='{a}' and event_type like 'cv_download%'$q$, 'cv_download_authorized:{E},cv_download_started:{E}');
 PERFORM pg_temp.eq('aE', pg_temp.ug('g'), 'refused');                                       -- second use
 PERFORM pg_temp.eq('s', $q$select count(*) from public.careers_application_events where application_id='{a}' and event_type='cv_download_started'$q$, '1');
 -- staff member deactivated after the grant was issued
 PERFORM pg_temp.sv('gl', 's', pg_temp.gq2('a_d','a','L','l'));
 PERFORM pg_temp.x('p', $q$update public.careers_admin_users set active=false where user_id='{L}'$q$);
 PERFORM pg_temp.eq('aL', pg_temp.ug('l'), 'refused'); PERFORM pg_temp.f('s', pg_temp.gq2('a_d','a','L','m'), 'active Careers staff only');
 PERFORM pg_temp.x('p', $q$update public.careers_admin_users set active=true where user_id='{L}'$q$);
 -- expired (a real 5 ms lifetime)
 PERFORM pg_temp.sv('gx', 's', pg_temp.gq2('a_d','a','A','e','5 milliseconds')); PERFORM pg_sleep(0.05);
 PERFORM pg_temp.eq('aA', pg_temp.ug('e'), 'refused');
 PERFORM pg_temp.f('s', pg_temp.gq2('a_d','a','A','f','6 minutes'), 'Invalid download grant lifetime');
 -- document removed after the grant was issued
 PERFORM pg_temp.sv('gd', 's', pg_temp.gq2('a_d','a','E','d'));
 PERFORM pg_temp.x('s', $q${U}deleted_at=now() where id='{a_d}'$q$);
 PERFORM pg_temp.eq('aE', pg_temp.ug('d'), 'refused'); PERFORM pg_temp.f('s', pg_temp.gq2('a_d','a','E','h'), 'Only a clean, released document');
 PERFORM pg_temp.eq('s', $q$select count(*) filter (where used_at is not null)||'/'||count(*) from public.careers_download_grants where application_id='{a}'$q$, '1/4');
 PERFORM pg_temp.ne('simultaneous uses of one grant NOT EXECUTED: single session (isolated database: passed with separate connections); carries test 39');
 END;
$t$);
SELECT pg_temp.test('C13', $t$  -- security results: each bound to the checksum of the examined file; both needed; nothing else releases
 DECLARE r text; BEGIN
 PERFORM pg_temp.app('a'); PERFORM pg_temp.doc('d', 'a', 70);                               -- fixture checksum: sixty-four letters d
 FOREACH r IN ARRAY ARRAY['aA','aE','aO','n'] LOOP PERFORM pg_temp.f(r, pg_temp.rc('d', repeat('d',64), 'passed', 'clean'), 'permission denied'); END LOOP;   -- unauthorized result submission
 PERFORM pg_temp.eq('s', pg_temp.rc('d', repeat('d',64), 'passed', 'error'), 'passed failed false');             -- inspection passed, scanner failed
 PERFORM pg_temp.f('s', $q${U}{REL} where id='{d}'$q$, 'violates check constraint');
 PERFORM pg_temp.eq('s', pg_temp.rc('d', repeat('d',64), 'passed', 'clean'), 'passed failed false');             -- a failed scan is not overwritten by a late answer
 PERFORM pg_temp.x('s', $q${U}scan_status='pending' where id='{d}'$q$);                                           -- queued again by the backend
 PERFORM pg_temp.eq('s', pg_temp.rc('d', repeat('d',64), 'rejected', 'clean'), 'passed clean true');             -- same document, both passed; the stored inspection result is final
 PERFORM pg_temp.eq('s', pg_temp.rc('d', repeat('d',64), 'passed', 'infected'), 'passed clean true');            -- repeated or contradicting later result changes nothing
 PERFORM pg_temp.eq('s', $q$select concat_ws('|', inspection_engine, scan_engine, (inspection_sha256=sha256), (scan_sha256=sha256), scan_attempts, bucket, (released_at is null)) from public.careers_application_documents where id='{d}'$q$, 'pdf-structure-v1|clamav-1.5|t|t|2|careers-cv-quarantine|t');
 PERFORM pg_temp.f('aA', $q${U}{REL} where id='{d}'$q$, 'permission denied'); PERFORM pg_temp.f('aE', $q${U}{REL} where id='{d}'$q$, 'permission denied');
 PERFORM pg_temp.x('s', $q${U}{REL} where id='{d}'$q$);
 PERFORM pg_temp.eq('s', $q${EV} application_id='{a}' and event_type like 'document_%'$q$, 'document_inspection_passed,document_received,document_released,document_scan_clean,document_scan_failed,document_scan_pending');
 -- malware scan passed, inspection missing
 PERFORM pg_temp.app('b'); PERFORM pg_temp.doc('d2', 'b', 71);
 PERFORM pg_temp.eq('s', pg_temp.rc('d2', repeat('d',64), 'error', 'clean'), 'pending clean false');
 PERFORM pg_temp.f('s', $q${U}{REL} where id='{d2}'$q$, 'violates check constraint');
 PERFORM pg_temp.eq('s', pg_temp.rc('d2', repeat('d',64), 'rejected', 'clean'), 'rejected clean false');         -- inspection rejects: never releasable
 PERFORM pg_temp.f('s', $q${U}{REL} where id='{d2}'$q$, 'violates check constraint');
 PERFORM pg_temp.eq('s', $q$select status from public.careers_applications where id='{b}'$q$, 'new');             -- the candidate is not rejected by a failed document
 -- result for other bytes, unknown values, missing engine: nothing is stored as a result
 PERFORM pg_temp.app('k'); PERFORM pg_temp.doc('d3', 'k', 72);
 PERFORM pg_temp.eq('s', pg_temp.rc('d3', repeat('e',64), 'passed', 'clean'), 'checksum_mismatch');
 PERFORM pg_temp.eq('s', $q$select concat_ws('|', inspection_status, scan_status, scan_attempts, scan_last_error_code, coalesce(inspection_sha256, scan_sha256, 'none')) from public.careers_application_documents where id='{d3}'$q$, 'pending|failed|1|checksum_mismatch|none');
 PERFORM pg_temp.x('s', $q${U}scan_status='pending' where id='{d3}'$q$);
 PERFORM pg_temp.eq('s', pg_temp.rc('d3', repeat('d',64), 'ok', 'clean'), 'malformed_result');
 PERFORM pg_temp.x('s', $q${U}scan_status='pending' where id='{d3}'$q$);
 PERFORM pg_temp.eq('s', pg_temp.rc('d3', repeat('d',64), 'passed', 'clean', '', 'clamav-1.5'), 'malformed_result');
 PERFORM pg_temp.eq('s', $q$select public.careers_record_document_checks('{d3}', repeat('d',64), null, null, 'clean', 'x')->>'code'$q$, 'malformed_result');
 PERFORM pg_temp.eq('s', $q$select public.careers_record_document_checks(gen_random_uuid(), repeat('d',64), 'passed', 'x', 'clean', 'x')->>'code'$q$, 'document_unknown');
 PERFORM pg_temp.eq('s', $q$select concat_ws('|', inspection_status, scan_status, scan_attempts) from public.careers_application_documents where id='{d3}'$q$, 'pending|failed|3');
 -- direct backend writes cannot bypass the binding
 PERFORM pg_temp.app('m'); PERFORM pg_temp.doc('d4', 'm', 73);
 PERFORM pg_temp.f('s', $q${U}inspection_status='passed', inspection_engine='x' where id='{d4}'$q$, 'careers_documents_inspection_checksum_check');
 PERFORM pg_temp.f('s', $q${U}inspection_status='passed', inspection_engine='x', inspection_sha256=repeat('e',64) where id='{d4}'$q$, 'careers_documents_inspection_checksum_check');
 PERFORM pg_temp.f('s', $q${U}scan_status='clean', scan_engine='x' where id='{d4}'$q$, 'careers_documents_scan_checksum_check');
 PERFORM pg_temp.f('s', $q${U}scan_status='clean', scan_engine='x', scan_sha256=repeat('e',64) where id='{d4}'$q$, 'careers_documents_scan_checksum_check');
 PERFORM pg_temp.f('s', $q${U}sha256=repeat('e',64) where id='{d4}'$q$, 'Document identity is permanent');       -- the bytes' checksum cannot be changed afterwards
 PERFORM pg_temp.f('s', $q${DI},inspection_sha256) values('{m}','66666666-6666-4666-8666-666666666673/77777777-7777-4777-8777-777777777773','cv.pdf','pdf',10,repeat('d',64),repeat('d',64))$q$, 'starts in quarantine with both checks pending');
 -- removed document; replacement starts a new lifecycle with both checks pending
 PERFORM pg_temp.x('s', $q${U}deleted_at=now() where id='{d4}'$q$);
 PERFORM pg_temp.eq('s', pg_temp.rc('d4', repeat('d',64), 'passed', 'clean'), 'document_removed');
 PERFORM pg_temp.doc('d5', 'm', 74);
 PERFORM pg_temp.eq('s', $q$select concat_ws('|', inspection_status, scan_status, bucket, coalesce(inspection_sha256, scan_sha256, 'none')) from public.careers_application_documents where id='{d5}'$q$, 'pending|pending|careers-cv-quarantine|none');
 PERFORM pg_temp.f('s', pg_temp.gq2('d5','m','E','r'), 'Only a clean, released document');
 END;
$t$);
-- ===== MIGRATION C REVISION 2: INDEPENDENT REVIEW CORRECTIONS C-R01 TO C-R06 (switch still on, simulated) =====
SELECT pg_temp.test('C15', $t$  -- C-R01: every outstanding upload address counts until it can no longer be used
 DECLARE cap text := $q$select coalesce(r->>'code','opened') from public.careers_upload_intent_open('rehearsal-open-role','{TH}','15 minutes',%s,%s) r$q$; BEGIN
 PERFORM pg_temp.x('s', $q$update public.careers_upload_intents set created_at=now()-interval '3 hours'$q$);       -- everything earlier has lapsed
 PERFORM pg_temp.op('q1'); PERFORM pg_temp.op('q2'); PERFORM pg_temp.op('q3'); PERFORM pg_temp.op('q4');
 PERFORM pg_temp.rx('s', pg_temp.sq('q1', '{"email":"q1@example.invalid"}'), '^APP-');                              -- q1 finalized
 PERFORM pg_temp.x('s', $q$update public.careers_upload_intents set expires_at=clock_timestamp() where id='{q2}'$q$);                     -- q2 refused (invalid file): ended at once
 PERFORM pg_temp.x('s', $q$update public.careers_upload_intents set removed_at=now() where id='{q3}'$q$);                                 -- q3 removed early
 PERFORM pg_temp.x('s', $q$update public.careers_upload_intents set expires_at=clock_timestamp()-interval '1 minute' where id='{q4}'$q$); -- q4 lapsed
 PERFORM pg_temp.eq('s', format(cap, 4, 2000), 'busy'); PERFORM pg_temp.eq('s', format(cap, 500, 4), 'busy');
 PERFORM pg_temp.eq('s', format(cap, 5, 5), 'opened'); PERFORM pg_temp.eq('s', format(cap, 5, 2000), 'busy');       -- exactly four were counted, now five
 PERFORM pg_temp.x('s', $q$update public.careers_upload_intents set created_at=clock_timestamp()-interval '134 minutes' where created_at > now()-interval '2 hours'$q$);
 PERFORM pg_temp.eq('s', format(cap, 5, 2000), 'busy');                                                             -- still usable: still counted
 PERFORM pg_temp.x('s', $q$update public.careers_upload_intents set created_at=clock_timestamp()-interval '136 minutes' where created_at > now()-interval '170 minutes'$q$);
 PERFORM pg_temp.eq('s', format(cap, 1, 1), 'opened');                                                              -- nothing can arrive any more
 PERFORM pg_temp.eq('s', $q$select (created_at > now() and expires_at > created_at)::text from public.careers_upload_intents order by created_at desc limit 1$q$, 'true');  -- stamped with the real time
 END;
$t$);
SELECT pg_temp.test('C16', $t$  -- C-R02: an anonymized application or candidate cannot be traced back to the person
 DECLARE an text := $q$update public.careers_%s set anonymized_at=now() where id='{%s}'$q$; BEGIN
 PERFORM pg_temp.app('a'); PERFORM pg_temp.app('b', 'jo', 'Ana.Fictional@Example.invalid ', ',repeat_of', $q$,'{a}'$q$); PERFORM pg_temp.doc('a_d', 'a', 80);
 PERFORM pg_temp.sv('n', 'aE', $q$insert into public.careers_application_notes(application_id,body) values('{a}','Ana Ficticia called from +52 55 1111 1111') returning id$q$);
 PERFORM pg_temp.x('s', $q$insert into public.careers_consents(application_id,candidate_id,purpose,action,notice_id,language) values('{a}','{a_c}','recruitment','granted','{N}','en'),('{b}','{b_c}','recruitment','granted','{N}','en')$q$);
 PERFORM pg_temp.er('a_c', 'candidate_id');
 PERFORM pg_temp.f('s', format(an, 'applications', 'a'), 'Anonymization requires a recorded erasure');                 -- an entry for the person is not enough
 PERFORM pg_temp.er('a');
 PERFORM pg_temp.f('s', format(an, 'applications', 'a'), 'only after its documents are deleted');
 PERFORM pg_temp.x('s', $q${U}deleted_at=now() where id='{a_d}'$q$);
 PERFORM pg_temp.eq('s', $q$select (count(*)>0)::text from public.careers_application_events where application_id='{a}' and candidate_id='{a_c}'$q$, 'true');
 PERFORM pg_temp.x('s', format(an, 'applications', 'a'));
 PERFORM pg_temp.eq('s', $q$select coalesce(candidate_id::text, matched_candidate_id::text, repeat_of::text, 'no links') from public.careers_applications where id='{a}'$q$, 'no links');
 PERFORM pg_temp.eq('s', $q$select coalesce(repeat_of::text,'cleared') from public.careers_applications where id='{b}'$q$, 'cleared');
 PERFORM pg_temp.eq('s', $q$select (select original_filename from public.careers_application_documents where id='{a_d}')||'|'||(select body from public.careers_application_notes where id='{n}')$q$, '[redacted]|[redacted]');
 PERFORM pg_temp.eq('s', $q$select concat_ws(',', (select count(*) from public.careers_application_events where application_id='{a}' and candidate_id is not null), (select count(*) from public.careers_consents where application_id='{a}' and candidate_id is not null),
  (select count(*) from public.careers_consents where application_id='{a}'), (select (count(*)>=3)::text from public.careers_application_events where application_id='{a}'))$q$, '0,0,1,true');   -- rows kept, link gone
 PERFORM pg_temp.f('s', $q$insert into public.careers_applications(job_id,candidate_id,submitted_first_name,repeat_of) values('{jo}','{b_c}','Ana','{a}')$q$, 'cannot refer to an anonymized application');
 -- the exception in the append-only rule is exactly that one change
 PERFORM pg_temp.f('s', $q$update public.careers_application_events set candidate_id=null where application_id='{b}'$q$, 'append-only');
 PERFORM pg_temp.f('s', $q$update public.careers_consents set candidate_id=null where application_id='{b}'$q$, 'append-only');
 PERFORM pg_temp.f('s', $q$update public.careers_application_events set candidate_id='{b_c}' where application_id='{a}'$q$, 'append-only');
 PERFORM pg_temp.f('s', $q$update public.careers_application_events set event_type='x' where application_id='{a}'$q$, '');
 PERFORM pg_temp.f('s', $q$delete from public.careers_application_events where application_id='{a}'$q$, '');
 PERFORM pg_temp.f('aA', $q$update public.careers_application_events set candidate_id=null where application_id='{b}'$q$, '');
 -- candidates
 PERFORM pg_temp.er('b_c', 'candidate_id');
 PERFORM pg_temp.f('s', format(an, 'candidates', 'b_c'), 'only after its applications and merged records');
 PERFORM pg_temp.sv('sr', 's', $q$insert into public.careers_candidates(first_name,email,source,source_reference) values('Ana','sr@example.invalid','manual','Referred by Ana Ficticia') returning id$q$);
 PERFORM pg_temp.cand('dup', 'dup@example.invalid'); PERFORM pg_temp.x('aA', $q$update public.careers_candidates set merged_into='{sr}' where id='{dup}'$q$);
 PERFORM pg_temp.sv('m', 's', $q$insert into public.careers_applications(job_id,matched_candidate_id,match_status,submitted_first_name) values('{jo}','{sr}','suggested','Ana') returning id$q$);
 PERFORM pg_temp.er('sr', 'candidate_id'); PERFORM pg_temp.er('dup', 'candidate_id');
 PERFORM pg_temp.f('s', format(an, 'candidates', 'sr'), 'only after its applications and merged records');
 PERFORM pg_temp.x('s', format(an, 'candidates', 'dup'));
 PERFORM pg_temp.eq('s', $q$select coalesce(merged_into::text,'unlinked') from public.careers_candidates where id='{dup}'$q$, 'unlinked');
 PERFORM pg_temp.x('s', format(an, 'candidates', 'sr'));
 PERFORM pg_temp.eq('s', $q$select coalesce(source_reference,'empty')||'|'||source from public.careers_candidates where id='{sr}'$q$, 'empty|manual');
 PERFORM pg_temp.eq('s', $q$select coalesce(matched_candidate_id::text,'none')||'|'||match_status from public.careers_applications where id='{m}'$q$, 'none|rejected');
 PERFORM pg_temp.f('s', $q$update public.careers_candidates set source_reference='Ana again' where id='{sr}'$q$, '');
 -- the fingerprint of the submitted details goes too; a repeated submission is then refused, not answered
 PERFORM pg_temp.op('k9'); PERFORM pg_temp.sv('r9', 's', pg_temp.sq('k9', '{"email":"k9@example.invalid"}'));
 PERFORM pg_temp.sv('a9', 's', $q$select id from public.careers_applications where reference='{r9}'$q$);
 PERFORM pg_temp.x('s', $q${U}deleted_at=now() where application_id='{a9}'$q$); PERFORM pg_temp.er('a9'); PERFORM pg_temp.x('s', format(an, 'applications', 'a9'));
 PERFORM pg_temp.eq('s', $q$select coalesce(payload_sha256,'cleared') from public.careers_upload_intents where id='{k9}'$q$, 'cleared');
 PERFORM pg_temp.eq('s', pg_temp.sq('k9', '{"email":"k9@example.invalid"}'), 'conflict');
 END;
$t$);
SELECT pg_temp.test('C17', $t$  -- C-R04: deadlines are judged at the real current time (this whole rehearsal is one transaction, so now() stands still)
 BEGIN PERFORM pg_temp.op('k1'); PERFORM pg_temp.op('k2');
 PERFORM pg_temp.x('s', $q$update public.careers_upload_intents set expires_at=clock_timestamp()+interval '250 milliseconds' where id='{k1}'$q$);
 PERFORM pg_sleep(0.4);
 PERFORM pg_temp.eq('s', $q$select (expires_at > now() and expires_at <= clock_timestamp())::text from public.careers_upload_intents where id='{k1}'$q$, 'true');   -- valid by the transaction's clock, lapsed in reality
 PERFORM pg_temp.eq('s', pg_temp.sq('k1', '{"email":"k1@example.invalid"}'), 'attempt_expired');
 PERFORM pg_temp.x('aA', $q$update public.careers_jobs set expires_at=clock_timestamp()+interval '250 milliseconds' where id='{jo}'$q$);
 PERFORM pg_sleep(0.4);
 PERFORM pg_temp.eq('s', $q$select public.careers_upload_intent_open('rehearsal-open-role','{TH}','15 minutes',500,2000)->>'code'$q$, 'closed');
 PERFORM pg_temp.eq('s', pg_temp.sq('k2', '{"email":"k2@example.invalid"}'), 'closed');
 PERFORM pg_temp.f('s', $q$insert into public.careers_applications(job_id,submitted_first_name) values('{jo}','Ana')$q$, 'not accepting applications');
 PERFORM pg_temp.x('aA', $q$update public.careers_jobs set expires_at=null where id='{jo}'$q$);
 PERFORM pg_temp.rx('s', pg_temp.sq('k2', '{"email":"k2@example.invalid"}'), '^APP-');
 PERFORM pg_temp.ne('a deadline passing during a wait for a lock NOT EXECUTED: single session (isolated database: passed with separate connections)');
 END;
$t$);
SELECT pg_temp.test('C18', $t$  -- C-R05: existing guarantees. A document always has a valid checksum; a result without the same checksum cannot be stored
 BEGIN PERFORM pg_temp.app('a'); PERFORM pg_temp.doc('a_d', 'a', 81);
 PERFORM pg_temp.eq('p', $q$select attnotnull::text from pg_attribute where attrelid='public.careers_application_documents'::regclass and attname='sha256'$q$, 'true');
 PERFORM pg_temp.f('s', $q$update public.careers_application_documents set deleted_at=now() where id='{a_d}' and false; {DI}) values('{a}','66666666-6666-4666-8666-666666666682/77777777-7777-4777-8777-777777777782','cv.pdf','pdf',10,null)$q$, 'null value');
 PERFORM pg_temp.f('s', $q${DI}) values('{a}','66666666-6666-4666-8666-666666666683/77777777-7777-4777-8777-777777777783','cv.pdf','pdf',10,'abc')$q$, 'check constraint');
 PERFORM pg_temp.f('s', $q${U}sha256=repeat('e',64) where id='{a_d}'$q$, 'Document identity is permanent');
 PERFORM pg_temp.f('s', $q${U}inspection_status='passed', inspection_engine='pdf-structure-v1' where id='{a_d}'$q$, 'careers_documents_inspection_checksum_check');
 PERFORM pg_temp.f('s', $q${U}inspection_status='passed', inspection_engine='pdf-structure-v1', inspection_sha256=repeat('e',64) where id='{a_d}'$q$, 'careers_documents_inspection_checksum_check');
 PERFORM pg_temp.f('s', $q${U}scan_status='clean', scan_engine='clamav-1.5' where id='{a_d}'$q$, 'careers_documents_scan_checksum_check');
 PERFORM pg_temp.f('s', $q${U}scan_status='infected', scan_engine='clamav-1.5', scan_sha256=repeat('e',64) where id='{a_d}'$q$, 'careers_documents_scan_checksum_check');
 PERFORM pg_temp.eq('s', pg_temp.rc('a_d', NULL, 'passed', 'clean'), 'checksum_mismatch');
 PERFORM pg_temp.eq('s', $q$select concat_ws('|', inspection_status, scan_status, coalesce(inspection_sha256, scan_sha256, 'none'), released_at is null) from public.careers_application_documents where id='{a_d}'$q$, 'pending|failed|none|t');
 END;
$t$);
SELECT pg_temp.test('C19', $t$  -- C-R06: nothing personal, no link and no authorization after an erasure
 BEGIN PERFORM pg_temp.rel('a', 84);
 PERFORM pg_temp.x('s', pg_temp.gq2('a_d','a','E','w'));                                                           -- issued while the document was available
 PERFORM pg_temp.x('s', $q${U}deleted_at=now() where id='{a_d}'$q$); PERFORM pg_temp.er('a');
 PERFORM pg_temp.x('s', $q$update public.careers_applications set anonymized_at=now() where id='{a}'$q$);
 PERFORM pg_temp.eq('aE', pg_temp.ug('w'), 'refused');                                                             -- an unused authorization dies with the erasure
 PERFORM pg_temp.f('s', pg_temp.gq2('a_d','a','E','v'), 'Only a clean, released document');
 PERFORM pg_temp.f('s', $q$insert into public.careers_consents(application_id,purpose,action,notice_id,language) values('{a}','recruitment','granted','{N}','en')$q$, 'Consent cannot be recorded for an anonymized record');
 PERFORM pg_temp.f('aE', $q$insert into public.careers_application_notes(application_id,body) values('{a}','x')$q$, 'Notes cannot be added to an anonymized application');
 PERFORM pg_temp.eq('p', $q$select string_agg(p.proname, ',' order by p.proname) from pg_proc p where p.pronamespace='public'::regnamespace and p.prosrc like '%FOR SHARE%'$q$,
  'careers_guard_document,careers_guard_download_grant,careers_stamp_staff_row,careers_submit_application,careers_validate_application');     -- one strategy: every writer shares the row the erasure takes
 PERFORM pg_temp.ne('writes racing an erasure NOT EXECUTED: single session (isolated database: passed with separate connections)');
 END;
$t$);
-- ===== MIGRATION C REVISION 3: C-R07 AND C-R08 =====
SELECT pg_temp.test('C20', $t$  -- C-R07: a withdrawal never brings back a candidate link removed by an anonymization; the withdrawal itself is kept
 DECLARE w text := $q$insert into public.careers_consents(application_id,candidate_id,purpose,action,notice_id,language,provenance) values(%s,%s,'recruitment','withdrawn','{N}','en','staff_recorded') returning coalesce(candidate_id::text,'no candidate')$q$;
  n text := $q$select concat_ws(',', count(*), count(*) filter (where candidate_id is not null), count(*) filter (where action='withdrawn'), count(*) filter (where action='granted')) from public.careers_consents where application_id='{%s}'$q$; BEGIN
 PERFORM pg_temp.app('a'); PERFORM pg_temp.app('b'); PERFORM pg_temp.cand('oc', 'other.person@example.invalid');
 PERFORM pg_temp.x('s', $q$insert into public.careers_consents(application_id,candidate_id,purpose,action,notice_id,language) values('{a}','{a_c}','recruitment','granted','{N}','en'),('{b}','{b_c}','recruitment','granted','{N}','en')$q$);
 PERFORM pg_temp.er('a'); PERFORM pg_temp.x('s', $q$update public.careers_applications set anonymized_at=now() where id='{a}'$q$);
 PERFORM pg_temp.eq('aA', format(w, $q$'{a}'$q$, $q$'{a_c}'$q$), 'no candidate');                                    -- recorded, link not recreated
 PERFORM pg_temp.eq('s', format(w, $q$'{a}'$q$, $q$'{a_c}'$q$), 'no candidate');                                     -- the backend is bound too
 PERFORM pg_temp.eq('aA', format(w, $q$'{a}'$q$, 'null'), 'no candidate');
 PERFORM pg_temp.eq('s', format(n, 'a'), '4,0,3,1');                                                                  -- earlier consent kept as evidence; no candidate anywhere
 PERFORM pg_temp.eq('s', $q$select count(*)||','||count(*) filter (where candidate_id is not null) from public.careers_application_events where application_id='{a}' and event_type='consent_withdrawn'$q$, '3,0');
 PERFORM pg_temp.f('s', $q$insert into public.careers_consents(application_id,purpose,action,notice_id,language) values('{a}','recruitment','granted','{N}','en')$q$, 'Consent cannot be recorded for an anonymized record');
 -- legitimate withdrawals are unchanged
 PERFORM pg_temp.eq('aA', format(w, $q$'{b}'$q$, $q$'{b_c}'$q$), '{b_c}');
 PERFORM pg_temp.eq('aA', format(w, 'null', $q$'{b_c}'$q$), '{b_c}');
 PERFORM pg_temp.eq('aA', format(w, $q$'{b}'$q$, 'null'), 'no candidate');
 PERFORM pg_temp.eq('aA', format(w, $q$'{b}'$q$, $q$'{oc}'$q$), 'no candidate');                                     -- another person is never attached to this application
 PERFORM pg_temp.eq('s', format(n, 'b'), '4,2,3,1');
 PERFORM pg_temp.f('aE', format(w, $q$'{b}'$q$, $q$'{b_c}'$q$), '');
 PERFORM pg_temp.ne('a withdrawal racing an erasure, in both orders NOT EXECUTED: single session (isolated database: passed with separate connections)');
 END;
$t$);
SELECT pg_temp.test('C21', $t$  -- C-R08: the privacy notice is chosen again after the wait for the email lock and before the first write
 DECLARE tail text := $q$substr(prosrc, strpos(prosrc, 'pg_advisory_xact_lock'))$q$; BEGIN
 PERFORM pg_temp.eq('p', $q$select ((length(prosrc) - length(replace(prosrc, 'notice_changed', ''))) / length('notice_changed'))::text from pg_proc where pronamespace='public'::regnamespace and proname='careers_submit_application'$q$, '2');
 PERFORM pg_temp.eq('p', format($q$select (strpos(%1$s, 'notice_changed') between 1 and strpos(%1$s, 'INSERT INTO') - 1)::text from pg_proc where pronamespace='public'::regnamespace and proname='careers_submit_application'$q$, tail), 'true');
 PERFORM pg_temp.op('k5'); PERFORM pg_temp.rx('s', pg_temp.sq('k5', '{"email":"k5@example.invalid"}'), '^APP-');     -- an unchanged notice is still accepted
 PERFORM pg_temp.ne('a notice taking effect during the wait for a lock NOT EXECUTED: single session (isolated database: passed with separate connections)');
 END;
$t$);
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
 PERFORM pg_temp.app('a'); PERFORM pg_temp.x('s', $q$insert into public.careers_erasure_log(application_id,scope,reason) values('{a}','anonymized','retention')$q$);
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
 PERFORM pg_temp.x('s', $q${U}inspection_status='passed', inspection_engine='pdf-structure-v1', inspection_sha256=sha256 where id='{d}'$q$);
 FOREACH s IN ARRAY ARRAY[$q$'pending'$q$, $q$'infected', scan_engine='clamav', scan_sha256=sha256$q$, $q$'failed'$q$] LOOP
  PERFORM pg_temp.f('s', $q${U}bucket='careers-cv', scan_status=$q$||s||$q$, released_at=now() where id='{d}'$q$, 'violates check constraint'); END LOOP;
 PERFORM pg_temp.f('s', $q${U}{REL} where id='{d}'$q$, 'violates check constraint');
 PERFORM pg_temp.x('s', $q${U}scan_status='clean', scan_engine='clamav', scan_sha256=sha256 where id='{d}'$q$);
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
  'careers_app_audit:sync_careers_app_audit_writer,careers_public_jobs:sync_careers_public_reader,careers_role:sync_careers_role_reader,careers_sync_public_and_audit:sync_careers_audit_writer,careers_use_download_grant:sync_careers_grant_consumer');
 FOREACH t IN ARRAY ARRAY['careers_candidates','careers_applications','careers_application_documents','careers_consents','careers_application_notes'] LOOP
  PERFORM pg_temp.eq('p', format($q$select has_table_privilege('sync_careers_app_audit_writer','public.%s','SELECT')::text$q$, t), 'false'); END LOOP; END;
 PERFORM pg_temp.eq('p', $q$select string_agg(table_name||':'||privilege_type, ',') from information_schema.role_table_grants where grantee='sync_careers_app_audit_writer'$q$, 'careers_application_events:INSERT');
 PERFORM pg_temp.eq('p', $q$select count(*) from pg_proc p where p.pronamespace='public'::regnamespace and proname like 'careers_%' and (proconfig is null or not 'search_path=pg_catalog' = any(proconfig))$q$, '0');
 PERFORM pg_temp.eq('p', $q$select count(*) from pg_proc p where p.pronamespace='public'::regnamespace and proname in ('careers_validate_application','careers_validate_candidate','careers_stamp_staff_row','careers_block_change','careers_guard_note','careers_app_audit','careers_apply_limit_hit','careers_apply_limits_purge','careers_actor','careers_guard_document','careers_guard_download_grant','careers_job_start','careers_job_finish') and (has_function_privilege('anon', p.oid, 'EXECUTE') or has_function_privilege('public', p.oid, 'EXECUTE'))$q$, '0');
$t$);
SELECT pg_temp.test('27', $t$
 DECLARE s text; BEGIN PERFORM pg_temp.app('a'); PERFORM pg_temp.doc('d', 'a', 1);
 PERFORM pg_temp.x('s', $q${U}scan_status='failed', scan_attempts=6 where id='{d}'$q$);
 PERFORM pg_temp.f('s', $q${U}scan_status='clean', scan_engine='clamav', scan_sha256=sha256 where id='{d}'$q$, 'A scan verdict is final');
 PERFORM pg_temp.f('s', $q${U}{REL} where id='{d}'$q$, 'violates check constraint');
 PERFORM pg_temp.f('s', $q${U}backed_up_at=now() where id='{d}'$q$, 'violates check constraint');
 PERFORM pg_temp.x('s', $q${U}scan_status='pending' where id='{d}'$q$);
 PERFORM pg_temp.f('s', $q${U}scan_attempts=0 where id='{d}'$q$, 'Scan attempts cannot be reset');
 PERFORM pg_temp.f('s', $q${U}scan_attempts=13 where id='{d}'$q$, 'violates check constraint');
 PERFORM pg_temp.x('s', $q${U}scan_status='infected', scan_engine='clamav', scan_sha256=sha256 where id='{d}'$q$);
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
 PERFORM pg_temp.x('s', $q${U}scan_status='clean', scan_engine='clamav', scan_sha256=sha256 where id='{d}'$q$);
 PERFORM pg_temp.f('s', pg_temp.gq('d','a','A','1'), 'Only a clean, released document');
 PERFORM pg_temp.x('s', $q${U}inspection_status='passed', inspection_engine='pdf-structure-v1', inspection_sha256=sha256 where id='{d}'$q$);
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
  IF i <> 'pending' THEN PERFORM pg_temp.x('s', format($q${U}inspection_status='%s', inspection_engine='pdf-structure-v1', inspection_sha256=sha256 where id='{d}'$q$, i)); END IF;
  IF s <> 'pending' THEN PERFORM pg_temp.x('s', format($q${U}scan_status='%s'%s where id='{d}'$q$, s, CASE WHEN s <> 'failed' THEN $q$, scan_engine='clamav', scan_sha256=sha256$q$ ELSE '' END)); END IF;
  IF i = 'passed' AND s = 'clean' THEN PERFORM pg_temp.x('s', $q${U}{REL} where id='{d}'$q$); PERFORM pg_temp.c(true);
  ELSE PERFORM pg_temp.f('s', $q${U}{REL} where id='{d}'$q$, 'violates check constraint'); PERFORM pg_temp.f('p', $q${U}{REL} where id='{d}'$q$, 'violates check constraint'); END IF;
 END LOOP; END LOOP; END;
 PERFORM pg_temp.app('a'); PERFORM pg_temp.doc('d', 'a', 30);
 PERFORM pg_temp.x('s', $q${U}inspection_status='rejected', inspection_engine='pdf-structure-v1', inspection_sha256=sha256 where id='{d}'$q$);
 PERFORM pg_temp.f('s', $q${U}inspection_status='passed', scan_status='clean', scan_engine='clamav', scan_sha256=sha256, {REL} where id='{d}'$q$, 'An inspection result is final');
 PERFORM pg_temp.f('s', $q${U}inspected_at=now()-interval '1 day' where id='{d}'$q$, 'An inspection result is final');
 PERFORM pg_temp.app('a'); PERFORM pg_temp.doc('d', 'a', 31);
 PERFORM pg_temp.x('s', $q${U}inspection_status='passed', inspection_engine='pdf-structure-v1', inspection_sha256=sha256, scan_status='clean', scan_engine='clamav', scan_sha256=sha256, deleted_at=now() where id='{d}'$q$);
 PERFORM pg_temp.f('s', $q${U}{REL} where id='{d}'$q$, 'A deleted document cannot be released');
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
 PERFORM pg_temp.x('s', $q$insert into public.careers_erasure_log(application_id,scope,reason) values('{a}','anonymized','retention')$q$);
 PERFORM pg_temp.x('s', $q$update public.careers_applications set status='withdrawn', anonymized_at=now(), submitted_first_name=null, submitted_email=null where id='{a}'$q$);
 PERFORM pg_temp.eq('s', $q${EV} application_id='{a}' and event_type<>'submitted'$q$, 'anonymized,match_confirmed,status_changed,status_changed');
 PERFORM pg_temp.app('b'); PERFORM pg_temp.doc('d', 'b', 50);
 PERFORM pg_temp.x('s', $q${U}inspection_status='passed', inspection_engine='pdf-structure-v1', inspection_sha256=sha256, scan_status='clean', scan_engine='clamav', scan_sha256=sha256, {REL} where id='{d}'$q$);
 PERFORM pg_temp.eq('s', $q${EV} application_id='{b}' and event_type like 'document_%'$q$, 'document_inspection_passed,document_received,document_released,document_scan_clean');
 PERFORM pg_temp.app('k'); PERFORM pg_temp.doc('d3', 'k', 51);
 PERFORM pg_temp.x('s', $q${U}inspection_status='rejected', inspection_engine='pdf-structure-v1', inspection_sha256=sha256, deleted_at=now() where id='{d3}'$q$);
 PERFORM pg_temp.eq('s', $q${EV} application_id='{k}' and event_type like 'document_%'$q$, 'document_deleted,document_inspection_rejected,document_received');
 PERFORM pg_temp.eq('s', $q$select detail->>'engine' from public.careers_application_events where application_id='{k}' and event_type='document_inspection_rejected'$q$, 'pdf-structure-v1');
 PERFORM pg_temp.cand('gone', 'gone@example.invalid'); PERFORM pg_temp.cand('tg', 'target@example.invalid');
 PERFORM pg_temp.x('s', $q$insert into public.careers_erasure_log(candidate_id,scope,reason) values('{gone}','anonymized','retention')$q$);
 PERFORM pg_temp.x('s', $q$update public.careers_candidates set anonymized_at=now(), merged_into='{tg}', first_name=null, last_name=null, email=null, phone=null where id='{gone}'$q$);
 PERFORM pg_temp.eq('s', $q${EV} candidate_id='{gone}' and event_type<>'candidate_created'$q$, 'candidate_anonymized,candidate_updated');
 PERFORM pg_temp.eq('s', $q$select (lower(string_agg(detail::text, ' ')) ~ 'example\.invalid|ana|ficticia|0000-0000')::text from public.careers_application_events where candidate_id='{gone}' or application_id in ('{a}','{b}','{k}')$q$, 'false');
$t$);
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
  'careers_public_jobs:sync_careers_public_reader,careers_role:sync_careers_role_reader,careers_sync_public_and_audit:sync_careers_audit_writer,careers_use_download_grant:sync_careers_grant_consumer');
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
 PERFORM pg_temp.eq('p', $q$select count(*) from pg_attribute a join pg_class c on c.oid=a.attrelid cross join lateral aclexplode(a.attacl) x left join pg_roles r on r.oid=x.grantee where c.relnamespace='public'::regnamespace and c.relname = any(pg_temp.nt()) and coalesce(r.rolname,'PUBLIC') not in ('authenticated','service_role','sync_careers_grant_consumer')$q$, '0');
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
-- ===== SWITCH BACK OFF; EXISTING RECORDS STILL UNTOUCHED =====
SELECT pg_temp.sw(false);
SELECT pg_temp.test('C14', $t$
 PERFORM pg_temp.eq('p', 'select public.careers_native_applications_enabled()::text', 'false');
 PERFORM pg_temp.eq('s', $q$select public.careers_upload_intent_open('rehearsal-open-role','{TH}','15 minutes',500,2000)->>'code'$q$, 'disabled');
 PERFORM pg_temp.c(pg_temp.fp() = (SELECT v FROM ids WHERE k='fp1'), 'structure changed during the tests: '||pg_temp.fp());
 PERFORM pg_temp.c((SELECT md5(coalesce(string_agg(to_jsonb(j)::text, '|' ORDER BY j.id), '')) FROM (SELECT id, reference, slug, title, status, application_url, published_at, expires_at, created_at, updated_at, updated_by FROM public.careers_jobs WHERE slug NOT LIKE 'rehearsal-%') j) = (SELECT v FROM ids WHERE k='vac0'), 'the existing vacancy changed');
 PERFORM pg_temp.eq('p', $q$select count(*) from public.careers_applications a join public.careers_jobs j on j.id=a.job_id where j.slug not like 'rehearsal-%'$q$, '0');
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
