-- ===== TEST HARNESS (temporary objects only; identities are the four temporary Auth accounts) =====
INSERT INTO ids VALUES ('A','6e1ae108-2980-44f1-a777-bddd8918cf6f'),('E','33f944e5-6929-4574-94fe-cd1d1b7a928d'),('O','a9d050d6-a4e5-4a72-a189-c0ea300fb7fb'),('L','04b1f76f-be03-427f-8d78-8f572617e473'),
 ('H', repeat('a',64)), ('U','update public.careers_application_documents set '), ('REL', $$bucket='careers-cv', released_at=now()$$),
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
CREATE FUNCTION pg_temp.mj(slug text) RETURNS void LANGUAGE sql AS $f$
 SELECT pg_temp.x('aA', format($q$insert into public.careers_jobs(slug,title,client_id,location_display,summary,about_opportunity,mandate,responsibilities,candidate_profile,opportunity_offers,public_company_description,application_url,public_company_name,public_company_website,public_company_logo_url,salary_min,salary_max,salary_currency,salary_period,salary_notes)
 values('rehearsal-%s','Industrial Leader','{CL}','Mexico','Public summary','Context','Mandate','Responsibilities','Profile','Offers','Industrial company','https://example.com/apply','Secret Client','https://secret.example','https://secret.example/logo.png',100,200,'MXN','MONTH','Hidden note')$q$, slug)) $f$;
-- shared fixtures: staff roles for the temporary identities, four fictional vacancies, one fictional privacy notice version
SELECT set_config('r.t','setup',true);
SELECT pg_temp.x('p', $q$insert into public.careers_admin_users(user_id,role) values ('{A}','admin'),('{E}','editor'),('{L}','editor')$q$);
DO $$ DECLARE s text; BEGIN
 FOREACH s IN ARRAY ARRAY['open','closed','expiring','draft'] LOOP
  PERFORM pg_temp.x('aA', format($q$insert into public.careers_jobs(slug,title,location_display,summary,about_opportunity,mandate,responsibilities,candidate_profile,opportunity_offers,public_company_description,application_url) values('rehearsal-%s-role','Fictional Role','Mexico','S','A','M','R','P','O','D','https://example.com/apply')$q$, s));
  IF s <> 'draft' THEN PERFORM pg_temp.x('aA', format($q$update public.careers_jobs set status='active' where slug='rehearsal-%s-role'$q$, s)); END IF;
  PERFORM pg_temp.sv('j'||left(s,1), 'p', format($q$select id from public.careers_jobs where slug='rehearsal-%s-role'$q$, s));
 END LOOP;
 PERFORM pg_temp.x('aA', $q$update public.careers_jobs set status='closed' where id='{jc}'$q$);
 -- A past expiry can only come from time passing; simulate it on the fictional vacancy as the table owner with triggers off.
 PERFORM pg_temp.x('p', $q$alter table public.careers_jobs disable trigger user; update public.careers_jobs set expires_at=now()-interval '1 hour' where id='{je}'; alter table public.careers_jobs enable trigger user$q$);
 PERFORM pg_temp.sv('N', 'aA', $q$insert into public.careers_privacy_notices(version,language,effective_from,content_sha256,public_url) values('test-1','en',now(),repeat('b',64),'https://example.com/privacy') returning id$q$);
 PERFORM pg_temp.sv('C', 'aA', $q$insert into public.careers_clients(id,name,website,internal_notes) values ('{CL}','Secret Client','https://secret.example','Private note') returning id$q$);
END $$;
