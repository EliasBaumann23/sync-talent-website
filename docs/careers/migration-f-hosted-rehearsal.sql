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
INSERT INTO ids VALUES ('fp0', pg_temp.fp()), ('fpre', '40aa8c90ae7a948f38f5ef708be00d96 (612 lines)'), ('vac0', 'd298c7094a4ea8024297754a52a64c36'), ('sp', current_setting('search_path'));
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
-- Snapshot of the real records immediately before the migration.
INSERT INTO ids VALUES
 ('jobs0', (SELECT count(*)||' '||md5(coalesce(string_agg(to_jsonb(j)::text, '|' ORDER BY j.id), '')) FROM public.careers_jobs j)),
 ('ev0', (SELECT count(*)||' '||md5(coalesce(string_agg(to_jsonb(e)::text, '|' ORDER BY e.id), '')) FROM public.careers_job_events e)),
 ('pub0', (SELECT count(*)||' '||md5(coalesce(string_agg(to_jsonb(p)::text, '|' ORDER BY p.slug), '')) FROM public.careers_public_positions p)),
 ('cnt0', (SELECT concat_ws(',', (SELECT count(*) FROM public.careers_applications), (SELECT count(*) FROM public.careers_candidates), (SELECT count(*) FROM public.careers_application_documents),
   (SELECT count(*) FROM public.careers_upload_intents), (SELECT count(*) FROM public.careers_consents))));
INSERT INTO ids VALUES ('grants0', (SELECT count(*)::text FROM information_schema.role_table_grants WHERE grantee IN ('anon','authenticated','service_role') AND table_schema='public' AND table_name LIKE 'careers\_%'));
SELECT set_config('r.t','setup',true);
-- ===== MIGRATION F, UNCHANGED EXCEPT THAT ITS OWN "BEGIN;" AND "COMMIT;" LINES ARE REMOVED =====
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
-- ===== AFTER MIGRATION F =====
INSERT INTO ids VALUES ('fp1', pg_temp.fp());
SELECT pg_temp.info('FINGERPRINT BEFORE '||(SELECT v FROM ids WHERE k='fp0')||' AFTER MIGRATION F '||(SELECT v FROM ids WHERE k='fp1'));
-- job: one complete fictional vacancy as the backend; s = slug, m = application method.
CREATE FUNCTION pg_temp.job(s text, m text, extra_cols text DEFAULT '', extra_vals text DEFAULT '') RETURNS text LANGUAGE sql AS $f$
 SELECT format($q$insert into public.careers_jobs(slug,title,function,employment_type,work_model,country,location_display,summary,about_opportunity,mandate,responsibilities,candidate_profile,opportunity_offers,client_visibility,public_company_description,application_method,application_url%s)
  values(%L,'Fictional Rehearsal Role','Operations','Full-time','On-site','Mexico','Testville','s','a','m','r','c','o','confidential','d',%L,%s%s)$q$, extra_cols, s, m, CASE m WHEN 'external' THEN $x$'https://example.invalid/apply'$x$ ELSE 'null' END, extra_vals) $f$;
CREATE FUNCTION pg_temp.act(s text) RETURNS text LANGUAGE sql AS $f$ SELECT format($q$update public.careers_jobs set status='active' where slug=%L$q$, s) $f$;
-- feed: what a visitor receives; n = number of vacancies whose address matches the pattern.
CREATE FUNCTION pg_temp.feed(pattern text) RETURNS text LANGUAGE sql AS $f$
 SELECT format($q$select count(*) from jsonb_array_elements(public.careers_public_jobs(null,0,100)) e where e->>'slug' like %L$q$, pattern) $f$;
CREATE FUNCTION pg_temp.one(s text) RETURNS text LANGUAGE sql AS $f$ SELECT format($q$select jsonb_array_length(public.careers_public_jobs(%L,0,100))$q$, s) $f$;
-- Rehearsal-only: the native switch is turned on and off again inside this transaction, as the migration owner, so that an
-- acceptance-test vacancy can be made active. The original text is restored and the fingerprint compared. Rolled back with everything else.
CREATE FUNCTION pg_temp.switch(v text) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN EXECUTE regexp_replace(pg_get_functiondef('public.careers_native_applications_enabled()'::regprocedure), 'SELECT (true|false)', 'SELECT '||v); END $f$;
SELECT pg_temp.test('F00', $t$  -- structure: two functions and one trigger added; nothing changed or removed; records untouched
 PERFORM pg_temp.c((SELECT v FROM ids WHERE k='fp0') = (SELECT v FROM ids WHERE k='fpre'), 'fingerprint before');
 PERFORM pg_temp.eq('p', $q$select count(*) from (select x from fp_pre except select x from pg_temp.fpl() x) q$q$, '0');
 PERFORM pg_temp.eq('p', $q$select count(*)||' '||string_agg(left(x,1), '' order by left(x,1)) from (select x from pg_temp.fpl() x except select x from fp_pre) q$q$, '3 ffg');
 PERFORM pg_temp.eq('p', $q$select string_agg(proname||':'||pg_get_userbyid(proowner)||':'||prosecdef||':'||provolatile::text||':'||proconfig::text||':'||coalesce(proacl::text,''), ' ; ' order by proname) from pg_proc where pronamespace='public'::regnamespace and proname in ('careers_export_snapshot','careers_guard_acceptance_window')$q$,
  (SELECT 'careers_export_snapshot:'||current_user||':false:s:{search_path=pg_catalog}:{'||current_user||'=X/'||current_user||',service_role=X/'||current_user||'} ; careers_guard_acceptance_window:'||current_user||':false:v:{search_path=pg_catalog}:{'||current_user||'=X/'||current_user||',service_role=X/'||current_user||'}'));
 PERFORM pg_temp.eq('p', $q$select string_agg(tgname, ',' order by tgname) from pg_trigger where tgrelid='public.careers_jobs'::regclass and not tgisinternal and tgenabled='O'$q$, 'careers_guard_acceptance_job,careers_guard_acceptance_window,careers_sync_public_and_audit,careers_validate_job');
 PERFORM pg_temp.c((SELECT count(*)||' '||md5(coalesce(string_agg(to_jsonb(j)::text, '|' ORDER BY j.id), '')) FROM public.careers_jobs j) = (SELECT v FROM ids WHERE k='jobs0'), 'vacancies changed by the migration');
 PERFORM pg_temp.c((SELECT count(*)||' '||md5(coalesce(string_agg(to_jsonb(e)::text, '|' ORDER BY e.id), '')) FROM public.careers_job_events e) = (SELECT v FROM ids WHERE k='ev0'), 'vacancy history changed by the migration');
 PERFORM pg_temp.c((SELECT count(*)||' '||md5(coalesce(string_agg(to_jsonb(p)::text, '|' ORDER BY p.slug), '')) FROM public.careers_public_positions p) = (SELECT v FROM ids WHERE k='pub0'), 'public list changed by the migration');
 PERFORM pg_temp.eq('p', 'select public.careers_native_applications_enabled()::text', 'false');
$t$);
SELECT pg_temp.test('F01', $t$  -- snapshot: the backend only; not a visitor, not a signed-in session; it adds no table permission
 PERFORM pg_temp.f('n', 'select public.careers_export_snapshot()', 'permission denied');
 PERFORM pg_temp.sv('nobody', 'p', 'select gen_random_uuid()');
 PERFORM pg_temp.f('anobody', 'select public.careers_export_snapshot()', 'permission denied');
 PERFORM pg_temp.eq('s', $q$select public.careers_export_snapshot()->>'format'$q$, 'sync-careers-export/2');
 PERFORM pg_temp.eq('s', $q$select count(*) from jsonb_object_keys(public.careers_export_snapshot()->'tables')$q$, '16');
 PERFORM pg_temp.eq('p', $q$select count(*) from information_schema.role_table_grants where grantee in ('anon','authenticated','service_role') and table_schema='public' and table_name like 'careers\_%'$q$, (SELECT v FROM ids WHERE k='grants0'));
$t$);
SELECT pg_temp.test('F02', $t$  -- snapshot: complete and equal to the tables, row for row, including a record written in this transaction
 PERFORM pg_temp.x('s', pg_temp.job('rehearsal-f-ext', 'external'));
 PERFORM pg_temp.eq('s', $q$select string_agg(k||'='||jsonb_array_length(v), ',' order by k) from jsonb_each(public.careers_export_snapshot()->'tables') e(k,v) where k in ('careers_jobs','careers_job_events','careers_admin_users','careers_clients','careers_applications','careers_erasure_log')$q$,
  (SELECT 'careers_admin_users='||(SELECT count(*) FROM public.careers_admin_users)||',careers_applications='||(SELECT count(*) FROM public.careers_applications)||',careers_clients='||(SELECT count(*) FROM public.careers_clients)||',careers_erasure_log='||(SELECT count(*) FROM public.careers_erasure_log)||',careers_job_events='||(SELECT count(*) FROM public.careers_job_events)||',careers_jobs='||(SELECT count(*) FROM public.careers_jobs)));
 PERFORM pg_temp.eq('s', $q$select md5((public.careers_export_snapshot()->'tables'->'careers_jobs')::text) = md5((select jsonb_agg(to_jsonb(j) order by j.id) from public.careers_jobs j)::text)$q$, 'true');
 PERFORM pg_temp.eq('s', $q$select (public.careers_export_snapshot()->>'snapshot') ~ '^[0-9]+:[0-9]+:'$q$, 'true');
$t$);
SELECT pg_temp.test('F03', $t$  -- regression: an ordinary vacancy is published, paused and republished exactly as before
 PERFORM pg_temp.x('s', pg_temp.act('rehearsal-f-ext'));
 PERFORM pg_temp.eq('n', pg_temp.one('rehearsal-f-ext'), '1');
 PERFORM pg_temp.x('s', $q$update public.careers_jobs set status='on_hold' where slug='rehearsal-f-ext'$q$);
 PERFORM pg_temp.x('s', pg_temp.act('rehearsal-f-ext'));
 PERFORM pg_temp.eq('p', $q$select string_agg(event_type, ',' order by event_type) from public.careers_job_events where job_id=(select id from public.careers_jobs where slug='rehearsal-f-ext')$q$, 'created,paused,published,reactivated');
 PERFORM pg_temp.x('s', pg_temp.job('rehearsal-f-real', 'native'));
 PERFORM pg_temp.f('s', pg_temp.act('rehearsal-f-real'), 'Native applications are not available yet');
$t$);
SELECT pg_temp.switch('true');
SELECT pg_temp.test('F04', $t$  -- acceptance window (switch on for this rehearsal only): while a fictional vacancy is active, no real native vacancy can become active
 PERFORM pg_temp.x('s', pg_temp.job('acceptance-test-rehearsal', 'native'));
 PERFORM pg_temp.x('s', pg_temp.act('acceptance-test-rehearsal'));
 PERFORM pg_temp.f('s', pg_temp.act('rehearsal-f-real'), 'while an acceptance-test vacancy is active');
 PERFORM pg_temp.f('s', pg_temp.job('rehearsal-f-direct', 'native', ',status', $x$,'active'$x$), '');
 PERFORM pg_temp.f('s', $q$update public.careers_jobs set application_method='native', application_url=null where slug='rehearsal-f-ext'$q$, '');
 PERFORM pg_temp.eq('p', $q$select count(*) from public.careers_jobs where status='active' and application_method='native' and left(slug,16) <> 'acceptance-test-'$q$, '0');
 PERFORM pg_temp.x('s', $q$update public.careers_jobs set summary='edited during the window' where slug='rehearsal-f-ext'$q$);
 PERFORM pg_temp.x('s', $q$update public.careers_jobs set summary='edited' where slug='acceptance-test-rehearsal'$q$);
 PERFORM pg_temp.eq('n', pg_temp.feed('acceptance-test-%'), '0');
$t$);
SELECT pg_temp.test('F05', $t$  -- after the window: a real native vacancy can be active again, and then no fictional vacancy can
 PERFORM pg_temp.x('s', $q$update public.careers_jobs set status='closed' where slug='acceptance-test-rehearsal'$q$);
 PERFORM pg_temp.x('s', pg_temp.act('rehearsal-f-real'));
 PERFORM pg_temp.x('s', pg_temp.job('acceptance-test-second', 'native'));
 PERFORM pg_temp.f('s', pg_temp.act('acceptance-test-second'), 'while a real native vacancy is active');
 PERFORM pg_temp.x('s', $q$update public.careers_jobs set status='on_hold' where slug='rehearsal-f-real'$q$);
 PERFORM pg_temp.x('s', pg_temp.act('acceptance-test-second'));
 PERFORM pg_temp.f('s', pg_temp.act('rehearsal-f-real'), 'while an acceptance-test vacancy is active');
 PERFORM pg_temp.x('s', $q$update public.careers_jobs set status='closed' where slug in ('acceptance-test-second','rehearsal-f-real')$q$);
$t$);
SELECT pg_temp.switch('false');
SELECT pg_temp.test('F06', $t$  -- after the tests: the switch is off with its original text; the structure equals the state right after the migration
 PERFORM pg_temp.eq('p', 'select public.careers_native_applications_enabled()::text', 'false');
 PERFORM pg_temp.c(pg_temp.fp() = (SELECT v FROM ids WHERE k='fp1'), 'fingerprint after the tests differs from the fingerprint after the migration: '||pg_temp.fp());
 PERFORM pg_temp.c((SELECT concat_ws(',', (SELECT count(*) FROM public.careers_applications), (SELECT count(*) FROM public.careers_candidates), (SELECT count(*) FROM public.careers_application_documents)) ) = (SELECT substring(v from '^[0-9]+,[0-9]+,[0-9]+') FROM ids WHERE k='cnt0'), 'candidate records changed');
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
