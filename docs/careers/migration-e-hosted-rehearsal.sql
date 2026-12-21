-- HOSTED ROLLBACK REHEARSAL of Migration E. PREPARED, NOT AUTHORIZED, NOT EXECUTED ON HOSTED.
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
INSERT INTO ids VALUES ('fp0', pg_temp.fp()), ('fpre', '242648e52e02b89fd707110a4f488023 (609 lines)'), ('vac0', 'd298c7094a4ea8024297754a52a64c36'), ('sp', current_setting('search_path'));
-- Refuse to start on an unexpected state (nothing has been written yet).
DO $$ BEGIN
 IF EXISTS (SELECT 1 FROM public.careers_jobs WHERE slug LIKE 'rehearsal-%') THEN RAISE EXCEPTION 'REHEARSAL_NOT_STARTED a rehearsal vacancy already exists'; END IF;
 IF to_regprocedure('public.careers_record_document_checks(uuid,text,text,text,text,text)') IS NULL THEN RAISE EXCEPTION 'REHEARSAL_NOT_STARTED Migration C is not installed'; END IF;
 IF (SELECT position('Migration D' IN prosrc) FROM pg_proc WHERE oid = 'public.careers_guard_document()'::regprocedure) = 0 THEN RAISE EXCEPTION 'REHEARSAL_NOT_STARTED Migration D is not installed'; END IF;
 IF to_regprocedure('public.careers_guard_acceptance_job()') IS NOT NULL THEN RAISE EXCEPTION 'REHEARSAL_NOT_STARTED Migration E is already installed'; END IF;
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
SELECT set_config('r.t','setup',true);
-- ===== MIGRATION E, UNCHANGED EXCEPT THAT ITS OWN "BEGIN;" AND "COMMIT;" LINES ARE REMOVED =====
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
-- ===== AFTER MIGRATION E =====
INSERT INTO ids VALUES ('fp1', pg_temp.fp());
SELECT pg_temp.info('FINGERPRINT BEFORE '||(SELECT v FROM ids WHERE k='fp0')||' AFTER MIGRATION E '||(SELECT v FROM ids WHERE k='fp1'));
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
SELECT pg_temp.test('E00', $t$  -- structure: one function body changed, one function, one trigger and one constraint added; nothing else
 PERFORM pg_temp.c((SELECT v FROM ids WHERE k='fp0') = (SELECT v FROM ids WHERE k='fpre'), 'fingerprint before');
 PERFORM pg_temp.eq('p', $q$select count(*)||' '||count(*) filter (where x ~ '^f public\.careers_sync_public_and_audit\(\)') from (select x from fp_pre except select x from pg_temp.fpl() x) q$q$, '1 1');
 PERFORM pg_temp.eq('p', $q$select count(*)||' '||string_agg(left(x,1), '' order by left(x,1)) from (select x from pg_temp.fpl() x except select x from fp_pre) q$q$, '4 ffgk');
 PERFORM pg_temp.eq('p', $q$select string_agg(proname||':'||pg_get_userbyid(proowner)||':'||prosecdef||':'||proconfig::text||':'||coalesce(proacl::text,''), ' ; ' order by proname) from pg_proc where pronamespace='public'::regnamespace and proname in ('careers_sync_public_and_audit','careers_guard_acceptance_job')$q$,
  (SELECT 'careers_guard_acceptance_job:'||current_user||':false:{search_path=pg_catalog}:{'||current_user||'=X/'||current_user||',service_role=X/'||current_user||'} ; careers_sync_public_and_audit:sync_careers_audit_writer:true:{search_path=pg_catalog}:'||(SELECT substring(x from 'acl=(\S*)') FROM fp_pre WHERE x ~ '^f public\.careers_sync_public_and_audit')));
 PERFORM pg_temp.eq('p', $q$select count(*) from pg_auth_members m where m.roleid='sync_careers_audit_writer'::regrole and (m.inherit_option or m.set_option)$q$, '0');
 PERFORM pg_temp.c((SELECT count(*)||' '||md5(coalesce(string_agg(to_jsonb(j)::text, '|' ORDER BY j.id), '')) FROM public.careers_jobs j) = (SELECT v FROM ids WHERE k='jobs0'), 'vacancies changed by the migration');
 PERFORM pg_temp.c((SELECT count(*)||' '||md5(coalesce(string_agg(to_jsonb(e)::text, '|' ORDER BY e.id), '')) FROM public.careers_job_events e) = (SELECT v FROM ids WHERE k='ev0'), 'vacancy history changed by the migration');
 PERFORM pg_temp.c((SELECT count(*)||' '||md5(coalesce(string_agg(to_jsonb(p)::text, '|' ORDER BY p.slug), '')) FROM public.careers_public_positions p) = (SELECT v FROM ids WHERE k='pub0'), 'public list changed by the migration');
 PERFORM pg_temp.eq('p', 'select public.careers_native_applications_enabled()::text', 'false');
$t$);
SELECT pg_temp.test('E01', $t$  -- regression: an ordinary vacancy is published, updated, paused and republished exactly as before
 PERFORM pg_temp.x('s', pg_temp.job('rehearsal-e-ext', 'external'));
 PERFORM pg_temp.eq('n', pg_temp.one('rehearsal-e-ext'), '0');
 PERFORM pg_temp.x('s', pg_temp.act('rehearsal-e-ext'));
 PERFORM pg_temp.eq('n', pg_temp.one('rehearsal-e-ext'), '1');
 PERFORM pg_temp.eq('n', pg_temp.feed('rehearsal-e-%'), '1');
 PERFORM pg_temp.x('s', $q$update public.careers_jobs set summary='changed' where slug='rehearsal-e-ext'$q$);
 PERFORM pg_temp.eq('n', $q$select public.careers_public_jobs('rehearsal-e-ext',0,100)->0->>'summary'$q$, 'changed');
 PERFORM pg_temp.x('s', $q$update public.careers_jobs set status='on_hold' where slug='rehearsal-e-ext'$q$);
 PERFORM pg_temp.eq('n', pg_temp.one('rehearsal-e-ext'), '0');
 PERFORM pg_temp.x('s', pg_temp.act('rehearsal-e-ext'));
 PERFORM pg_temp.eq('n', pg_temp.one('rehearsal-e-ext'), '1');
 PERFORM pg_temp.eq('p', $q$select string_agg(event_type, ',' order by event_type) from public.careers_job_events where job_id=(select id from public.careers_jobs where slug='rehearsal-e-ext')$q$, 'created,paused,published,reactivated,updated');
$t$);
SELECT pg_temp.test('E02', $t$  -- an acceptance-test vacancy can exist, but cannot be active while native applications are off
 PERFORM pg_temp.x('s', pg_temp.job('acceptance-test-rehearsal', 'native'));
 PERFORM pg_temp.f('s', pg_temp.act('acceptance-test-rehearsal'), 'Native applications are not available yet');
 PERFORM pg_temp.eq('p', $q$select count(*) from public.careers_public_positions where slug like 'acceptance-test-%'$q$, '0');
$t$);
SELECT pg_temp.switch('true');
SELECT pg_temp.test('E03', $t$  -- active acceptance-test vacancy (switch on for this rehearsal only): never in the public list, by list, by direct request, or stored
 PERFORM pg_temp.eq('p', 'select public.careers_native_applications_enabled()::text', 'true');
 PERFORM pg_temp.x('s', pg_temp.act('acceptance-test-rehearsal'));
 PERFORM pg_temp.eq('p', $q$select status||':'||(published_at is not null) from public.careers_jobs where slug='acceptance-test-rehearsal'$q$, 'active:true');
 PERFORM pg_temp.eq('p', $q$select count(*) from public.careers_public_positions where slug like 'acceptance-test-%'$q$, '0');
 PERFORM pg_temp.eq('n', pg_temp.one('acceptance-test-rehearsal'), '0');
 PERFORM pg_temp.eq('n', pg_temp.feed('acceptance-test-%'), '0');
 PERFORM pg_temp.eq('a', pg_temp.one('acceptance-test-rehearsal'), '0');
 PERFORM pg_temp.eq('n', pg_temp.feed('rehearsal-e-%'), '1');
 PERFORM pg_temp.x('s', $q$update public.careers_jobs set summary='edited while active' where slug='acceptance-test-rehearsal'$q$);
 PERFORM pg_temp.eq('p', $q$select count(*) from public.careers_public_positions where slug like 'acceptance-test-%'$q$, '0');
 PERFORM pg_temp.eq('p', $q$select string_agg(event_type, ',' order by event_type) from public.careers_job_events where job_id=(select id from public.careers_jobs where slug='acceptance-test-rehearsal')$q$, 'created,published,updated');
 PERFORM pg_temp.f('n', $q$select count(*) from public.careers_jobs$q$, 'permission denied');
$t$);
SELECT pg_temp.test('E04', $t$  -- the public list itself refuses such a row, for the backend and for the owner
 PERFORM pg_temp.f('s', $q$insert into public.careers_public_positions(slug,published_at,payload) values('acceptance-test-forced',now(),'{}')$q$, 'careers_public_positions_no_acceptance');
 PERFORM pg_temp.f('p', $q$insert into public.careers_public_positions(slug,published_at,payload) values('acceptance-test-forced',now(),'{}')$q$, 'careers_public_positions_no_acceptance');
 PERFORM pg_temp.f('s', $q$update public.careers_public_positions set slug='acceptance-test-renamed' where slug='rehearsal-e-ext'$q$, 'careers_public_positions_no_acceptance');
 PERFORM pg_temp.eq('n', pg_temp.one('rehearsal-e-ext'), '1');
$t$);
SELECT pg_temp.test('E05', $t$  -- the marker is permanent in both directions
 PERFORM pg_temp.x('s', pg_temp.job('rehearsal-e-draft', 'native'));
 PERFORM pg_temp.f('s', $q$update public.careers_jobs set slug='acceptance-test-renamed' where slug='rehearsal-e-draft'$q$, 'marker of a vacancy is permanent');
 PERFORM pg_temp.x('s', pg_temp.job('acceptance-test-draft', 'native'));
 PERFORM pg_temp.f('s', $q$update public.careers_jobs set slug='rehearsal-e-unmarked' where slug='acceptance-test-draft'$q$, 'marker of a vacancy is permanent');
 PERFORM pg_temp.x('s', $q$update public.careers_jobs set slug='acceptance-test-draft-2' where slug='acceptance-test-draft'$q$);
 PERFORM pg_temp.x('s', $q$update public.careers_jobs set slug='rehearsal-e-draft-2' where slug='rehearsal-e-draft'$q$);
$t$);
SELECT pg_temp.test('E06', $t$  -- an acceptance-test vacancy is always native, confidential and without a client
 PERFORM pg_temp.f('s', pg_temp.job('acceptance-test-ext', 'external'), 'native, confidential and has no client');
 PERFORM pg_temp.f('s', $q$update public.careers_jobs set application_method='external', application_url='https://example.invalid/a' where slug='acceptance-test-draft-2'$q$, 'native, confidential and has no client');
 PERFORM pg_temp.f('s', $q$update public.careers_jobs set client_visibility='named' where slug='acceptance-test-draft-2'$q$, 'native, confidential and has no client');
 PERFORM pg_temp.sv('cl', 's', $q$insert into public.careers_clients(name) values('Fictional Rehearsal Client') returning id$q$);
 PERFORM pg_temp.f('s', $q$update public.careers_jobs set client_id='{cl}' where slug='acceptance-test-draft-2'$q$, 'native, confidential and has no client');
$t$);
SELECT pg_temp.test('E07', $t$  -- who may create one: the backend; not a visitor, not a signed-in session without the Admin role
 PERFORM pg_temp.f('n', pg_temp.job('acceptance-test-visitor', 'native'), 'permission denied');
 PERFORM pg_temp.sv('nobody', 'p', 'select gen_random_uuid()');
 PERFORM pg_temp.f('anobody', pg_temp.job('acceptance-test-outsider', 'native'), '');
 PERFORM pg_temp.eq('p', $q$select count(*) from public.careers_jobs where slug in ('acceptance-test-visitor','acceptance-test-outsider')$q$, '0');
 PERFORM pg_temp.ne('Editor refused, Admin allowed NOT EXECUTED here: this rehearsal creates no sign-in identity. Executed locally (recruiter suite P3) and in the hosted acceptance run');
$t$);
SELECT pg_temp.test('E08', $t$  -- applications: the database opens an attempt for it only for the backend; a visitor cannot call the operation at all
 PERFORM pg_temp.f('n', $q$select public.careers_upload_intent_open('acceptance-test-rehearsal', repeat('a',64), interval '30 minutes', 500, 5000)$q$, 'permission denied');
 PERFORM pg_temp.f('anobody', $q$select public.careers_upload_intent_open('acceptance-test-rehearsal', repeat('a',64), interval '30 minutes', 500, 5000)$q$, 'permission denied');
 PERFORM pg_temp.eq('s', $q$select (public.careers_upload_intent_open('acceptance-test-rehearsal', repeat('a',64), interval '30 minutes', 500, 5000))->>'ok'$q$, 'true');
 PERFORM pg_temp.eq('p', $q$select count(*) from public.careers_public_positions where slug like 'acceptance-test-%'$q$, '0');
 PERFORM pg_temp.x('s', $q$update public.careers_jobs set status='closed' where slug='acceptance-test-rehearsal'$q$);
 PERFORM pg_temp.eq('s', $q$select (public.careers_upload_intent_open('acceptance-test-rehearsal', repeat('b',64), interval '30 minutes', 500, 5000))->>'code'$q$, 'closed');
 PERFORM pg_temp.eq('n', pg_temp.feed('acceptance-test-%'), '0');
$t$);
SELECT pg_temp.switch('false');
SELECT pg_temp.test('E09', $t$  -- after the tests: the switch is off with its original text; the structure equals the state right after the migration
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
