-- HOSTED ROLLBACK REHEARSAL of Migration B revision 1. PREPARED, NOT AUTHORIZED, NOT EXECUTED ON HOSTED.
-- Never commits: there is no COMMIT in this script, the last statement always raises REHEARSAL_RESULT, and a ROLLBACK
-- follows it. Fictional data only. Existing triggers are never switched off.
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
INSERT INTO ids VALUES ('fp0', pg_temp.fp()), ('fpre', '31ee9763f50ef95cc8e39f4b793cd317 (586 lines)'), ('sp', current_setting('search_path')),
 ('A','07dd02df-baf5-4332-9258-ea45f126a9a6'), ('E','8e08e821-41a2-42b4-9050-6d9aeb295625'), ('O','6bdf6b1a-7cb0-4ca7-97ef-b8002560bb8b'), ('L','1ca58a59-69d7-4b5c-83ce-61d42c979d2f');
-- Refuse to start on an unexpected state (nothing has been written yet).
DO $$ BEGIN
 IF (SELECT count(*) FROM auth.users u JOIN ids i ON i.v = u.id::text WHERE i.k IN ('A','E','O','L')) <> 4 THEN RAISE EXCEPTION 'REHEARSAL_NOT_STARTED the four temporary identities do not exist'; END IF;
 IF EXISTS (SELECT 1 FROM public.careers_admin_users r JOIN ids i ON i.v = r.user_id::text) THEN RAISE EXCEPTION 'REHEARSAL_NOT_STARTED a temporary identity already holds a Careers role'; END IF;
 IF EXISTS (SELECT 1 FROM public.careers_jobs WHERE slug LIKE 'rehearsal-%') THEN RAISE EXCEPTION 'REHEARSAL_NOT_STARTED a rehearsal vacancy already exists'; END IF;
 IF EXISTS (SELECT 1 FROM pg_attribute WHERE attrelid='public.careers_jobs'::regclass AND attname='application_method') THEN RAISE EXCEPTION 'REHEARSAL_NOT_STARTED Migration B is already installed'; END IF;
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
-- ===== BEFORE THE MIGRATION: staff roles for the temporary identities and four fictional "existing" vacancies =====
CREATE FUNCTION pg_temp.sw(turn_on boolean) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN EXECUTE format('CREATE OR REPLACE FUNCTION public.careers_native_applications_enabled() RETURNS boolean LANGUAGE sql STABLE SET search_path = pg_catalog AS $s$%s SELECT %s%s$s$', chr(10), CASE WHEN turn_on THEN 'true' ELSE 'false' END, chr(10)); END $f$;
-- bj: a complete fictional vacancy with an explicit method ('' = leave the method to the database default; url '' = no address).
CREATE FUNCTION pg_temp.bj(ru text, slug text, method text, url text) RETURNS text LANGUAGE sql AS $f$
 SELECT pg_temp.run(ru, format($q$insert into public.careers_jobs(slug,title,location_display,summary,about_opportunity,mandate,responsibilities,candidate_profile,opportunity_offers,public_company_description%s%s)
  values('rehearsal-%s','Fictional Role','Mexico','S','A','M','R','P','O','D'%s%s)$q$, CASE WHEN method<>'' THEN ',application_method' ELSE '' END, CASE WHEN url<>'' THEN ',application_url' ELSE '' END,
  slug, CASE WHEN method<>'' THEN ','||quote_literal(method) ELSE '' END, CASE WHEN url<>'' THEN ','||quote_literal(url) ELSE '' END), false) $f$;
CREATE FUNCTION pg_temp.jv(slug text, col text) RETURNS text LANGUAGE sql AS $f$ SELECT pg_temp.v('p', format($q$select coalesce(%s::text,'<null>') from public.careers_jobs where slug='rehearsal-%s'$q$, col, slug)) $f$;
CREATE FUNCTION pg_temp.feed(slug text) RETURNS jsonb LANGUAGE sql AS $f$ SELECT pg_temp.v('n', format($q$select public.careers_public_jobs('rehearsal-%s')$q$, slug))::jsonb $f$;
SELECT set_config('r.t','setup',true);
SELECT pg_temp.x('p', $q$insert into public.careers_admin_users(user_id,role) values ('{A}','admin'),('{E}','editor'),('{L}','editor')$q$);
SELECT pg_temp.sv('C', 'aA', $q$insert into public.careers_clients(id,name,website,internal_notes) values ('{CL}','Secret Client','https://secret.example','Private note') returning id$q$);
DO $$ DECLARE s text; BEGIN
 FOREACH s IN ARRAY ARRAY['lg-active','lg-hold','lg-draft-url'] LOOP
  PERFORM pg_temp.x('aA', format($q$insert into public.careers_jobs(slug,title,location_display,summary,about_opportunity,mandate,responsibilities,candidate_profile,opportunity_offers,public_company_description,application_url) values('rehearsal-%s','Fictional Role','Mexico','S','A','M','R','P','O','D','https://example.com/apply/%s')$q$, s, s));
 END LOOP;
 PERFORM pg_temp.x('aA', $q$insert into public.careers_jobs(slug,title) values('rehearsal-lg-draft-nourl','Fictional Draft')$q$);
 PERFORM pg_temp.x('aA', $q$update public.careers_jobs set status='active' where slug in ('rehearsal-lg-active','rehearsal-lg-hold')$q$);
 PERFORM pg_temp.x('aA', $q$update public.careers_jobs set status='on_hold' where slug='rehearsal-lg-hold'$q$);
END $$;
-- Snapshot of every vacancy (real and fictional), every history event and every public copy, immediately before the migration.
INSERT INTO ids VALUES
 ('jobs0', (SELECT count(*)||' '||md5(coalesce(string_agg(to_jsonb(j)::text, '|' ORDER BY j.id), '')) FROM public.careers_jobs j)),
 ('ev0', (SELECT count(*)||' '||md5(coalesce(string_agg(to_jsonb(e)::text, '|' ORDER BY e.id), '')) FROM public.careers_job_events e)),
 ('pos0', (SELECT count(*)||' '||md5(coalesce(string_agg(to_jsonb(p)::text, '|' ORDER BY p.slug), '')) FROM public.careers_public_positions p)),
 ('apps0', (SELECT count(*)::text FROM public.careers_applications)),
 ('cnt0', (SELECT concat_ws(',', (SELECT count(*) FROM pg_class WHERE relnamespace='public'::regnamespace AND relkind='r'), (SELECT count(*) FROM pg_proc WHERE pronamespace='public'::regnamespace),
   (SELECT count(*) FROM pg_policy), (SELECT count(*) FROM pg_trigger WHERE NOT tgisinternal), (SELECT count(*) FROM pg_index i JOIN pg_class c ON c.oid=i.indrelid WHERE c.relnamespace='public'::regnamespace), (SELECT count(*) FROM pg_roles), (SELECT count(*) FROM pg_auth_members))));
-- ===== MIGRATION B REVISION 1, UNCHANGED EXCEPT THAT ITS OWN "BEGIN;" AND "COMMIT;" LINES ARE REMOVED =====
-- PROPOSAL ONLY: Migration B, revision 1 (application method on vacancies). NOT EXECUTED.
-- Submit through the Supabase migration tool only after explicit approval. One transaction; any failure undoes everything.
-- Adds one column, two constraints and one function; replaces the body of three existing functions (owners, permissions and
-- signatures untouched). No DROP, no data change, no new table, role, policy, trigger or index. Fails if already applied.
SET LOCAL lock_timeout = '5s';

-- 0. State before, kept only for the end-state assertions below.
CREATE TEMP TABLE careers_b_before ON COMMIT DROP AS
 SELECT p.proname AS name, p.proowner AS owner, coalesce(p.proacl::text,'') AS acl, p.prosecdef AS secdef, coalesce(p.proconfig::text,'') AS config, p.provolatile AS vol
 FROM pg_catalog.pg_proc AS p WHERE p.pronamespace = 'public'::regnamespace AND p.proname IN ('careers_validate_job','careers_public_payload','careers_validate_application')
 UNION ALL SELECT 'table careers_jobs', c.relowner, coalesce(c.relacl::text,''), c.relforcerowsecurity, c.relrowsecurity::text, 'x' FROM pg_catalog.pg_class AS c WHERE c.oid = 'public.careers_jobs'::regclass
 UNION ALL SELECT 'jobs', 0, count(*)::text, false, '', 'x' FROM public.careers_jobs;

-- 1. The application method. Adding the column with a fixed default fills every existing vacancy with 'external' without
--    firing a trigger, so no existing row is rewritten by a rule, no history event is produced and no date changes.
--    The default is then changed, so that vacancies created from now on are native unless stated otherwise.
ALTER TABLE public.careers_jobs ADD COLUMN application_method text NOT NULL DEFAULT 'external';
ALTER TABLE public.careers_jobs ALTER COLUMN application_method SET DEFAULT 'native';
ALTER TABLE public.careers_jobs ADD CONSTRAINT careers_jobs_application_method_check CHECK (application_method IN ('native','external'));
ALTER TABLE public.careers_jobs ADD CONSTRAINT careers_jobs_native_without_url_check CHECK (application_method = 'external' OR application_url IS NULL);

-- 2. The switch for native applications. It is a function that returns a fixed value, not a stored setting: no table,
--    no policy and no API request can change it. Turning native applications on needs a later, separately approved migration.
CREATE FUNCTION public.careers_native_applications_enabled() RETURNS boolean LANGUAGE sql STABLE SET search_path = pg_catalog AS $$
 SELECT false
$$;
REVOKE ALL ON FUNCTION public.careers_native_applications_enabled() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.careers_native_applications_enabled() TO authenticated, service_role;

-- 3. Public allowlist: adds the method; shows the external address only for an external vacancy.
CREATE OR REPLACE FUNCTION public.careers_public_payload(j public.careers_jobs) RETURNS jsonb LANGUAGE sql IMMUTABLE SET search_path = pg_catalog AS $$
 SELECT jsonb_build_object(
  'slug',j.slug,'reference',j.reference,'title',j.title,'function',j.function,'industry',j.industry,'employment_type',j.employment_type,'work_model',j.work_model,'seniority',j.seniority,
  'city',j.city,'state_region',j.state_region,'country',j.country,'location_display',j.location_display,'remote_eligibility',j.remote_eligibility,
  'summary',j.summary,'about_opportunity',j.about_opportunity,'mandate',j.mandate,'responsibilities',j.responsibilities,'candidate_profile',j.candidate_profile,'opportunity_offers',j.opportunity_offers,
  'public_company_description',j.public_company_description,
  'public_company_name',CASE WHEN j.client_visibility='named' AND j.client_publication_approved THEN j.public_company_name END,
  'public_company_website',CASE WHEN j.client_visibility='named' AND j.client_publication_approved THEN j.public_company_website END,
  'public_company_logo_url',CASE WHEN j.client_visibility='named' AND j.client_publication_approved THEN j.public_company_logo_url END,
  'salary_min',CASE WHEN j.salary_visibility THEN j.salary_min END,'salary_max',CASE WHEN j.salary_visibility THEN j.salary_max END,'salary_currency',CASE WHEN j.salary_visibility THEN j.salary_currency END,'salary_period',CASE WHEN j.salary_visibility THEN j.salary_period END,'salary_notes',CASE WHEN j.salary_visibility THEN j.salary_notes END,
  'application_method',j.application_method,'application_url',CASE WHEN j.application_method='external' THEN j.application_url END,'application_instructions',j.application_instructions,'published_at',j.published_at,'expires_at',j.expires_at)
$$;

-- 4. Vacancy rules. Identical to the installed function except for the two passages marked "Migration B".
CREATE OR REPLACE FUNCTION public.careers_validate_job() RETURNS trigger LANGUAGE plpgsql SET search_path = pg_catalog AS $$
DECLARE
 actor_role text := public.careers_role(); old_sensitive jsonb; new_sensitive jsonb; internal_client public.careers_clients; public_text text; private_value text;
BEGIN
 -- Trusted maintenance may bypass via service_role only; normal identities must hold a role.
 IF actor_role IS NULL AND current_user<>'service_role' THEN RAISE EXCEPTION 'Authorized Careers role required'; END IF;
 IF NEW.slug !~ '^[a-z0-9]+(-[a-z0-9]+)*$' THEN RAISE EXCEPTION 'Use a lowercase slug with hyphens'; END IF;
 NEW.title=btrim(NEW.title);
 IF NEW.title='' THEN RAISE EXCEPTION 'Job title required'; END IF;
 -- Migration B: one destination per vacancy. A native vacancy never stores an external address.
 IF NEW.application_method='native' AND NEW.application_url IS NOT NULL THEN RAISE EXCEPTION 'A native vacancy cannot carry an external application URL'; END IF;
 IF TG_OP='INSERT' THEN
  -- Database generates identity/reference; duplicate rows cannot preserve old references/dates.
  NEW.id=gen_random_uuid(); NEW.reference='ST-'||extract(year FROM now())::text||'-'||upper(substr(replace(NEW.id::text,'-',''),1,12));
  NEW.created_at=now(); NEW.created_by=auth.uid(); NEW.published_at=NULL;
  IF NEW.status<>'draft' THEN RAISE EXCEPTION 'Create as Draft, then publish explicitly'; END IF;
 ELSE
  IF NEW.id IS DISTINCT FROM OLD.id OR NEW.reference IS DISTINCT FROM OLD.reference OR (OLD.published_at IS NOT NULL AND NEW.slug IS DISTINCT FROM OLD.slug) THEN RAISE EXCEPTION 'IDs, references and published slugs are permanent'; END IF;
  NEW.created_at=OLD.created_at; NEW.created_by=OLD.created_by; NEW.published_at=OLD.published_at;
  IF OLD.status='archived' AND NEW.status NOT IN ('archived','draft') THEN RAISE EXCEPTION 'Restore archived jobs to Draft before publishing'; END IF;
 END IF;
 new_sensitive=jsonb_build_array(NEW.client_id,NEW.client_visibility,NEW.public_company_name,NEW.public_company_website,NEW.public_company_logo_url,NEW.client_publication_approved,NEW.salary_visibility);
 IF TG_OP='UPDATE' THEN old_sensitive=jsonb_build_array(OLD.client_id,OLD.client_visibility,OLD.public_company_name,OLD.public_company_website,OLD.public_company_logo_url,OLD.client_publication_approved,OLD.salary_visibility); END IF;
 IF actor_role='editor' THEN
  IF NEW.status<>'draft' OR (TG_OP='UPDATE' AND OLD.status<>'draft') THEN RAISE EXCEPTION 'Editors can only manage Draft content'; END IF;
  IF TG_OP='INSERT' THEN
   IF NEW.client_visibility<>'confidential' OR NEW.client_publication_approved OR NEW.salary_visibility OR NEW.public_company_name IS NOT NULL OR NEW.public_company_website IS NOT NULL OR NEW.public_company_logo_url IS NOT NULL THEN RAISE EXCEPTION 'Admin approval required for identifying fields and public salary'; END IF;
  ELSIF new_sensitive IS DISTINCT FROM old_sensitive THEN RAISE EXCEPTION 'Only Admin may change sensitive confidentiality settings'; END IF;
 END IF;
 -- Named approvals never survive a client identity/visibility change.
 IF TG_OP='UPDATE' AND jsonb_build_array(NEW.client_id,NEW.client_visibility,NEW.public_company_name,NEW.public_company_website,NEW.public_company_logo_url) IS DISTINCT FROM jsonb_build_array(OLD.client_id,OLD.client_visibility,OLD.public_company_name,OLD.public_company_website,OLD.public_company_logo_url) THEN
  NEW.client_publication_approved=false;
 END IF;
 IF NEW.client_visibility='confidential' THEN NEW.client_publication_approved=false; END IF;
 IF NEW.salary_min::text IN ('NaN','Infinity','-Infinity') OR NEW.salary_max::text IN ('NaN','Infinity','-Infinity') OR NEW.salary_min<0 OR NEW.salary_max<0 THEN RAISE EXCEPTION 'Salary values must be finite and nonnegative'; END IF;
 IF (NEW.salary_min IS NULL)<>(NEW.salary_max IS NULL) THEN RAISE EXCEPTION 'Provide both salary bounds or neither'; END IF;
 IF NEW.salary_min IS NOT NULL THEN
  IF NEW.salary_max<NEW.salary_min THEN RAISE EXCEPTION 'Salary maximum cannot be below minimum'; END IF;
  IF coalesce(NEW.salary_currency,'') !~ '^[A-Z]{3}$' OR coalesce(NEW.salary_period,'') NOT IN ('HOUR','DAY','WEEK','MONTH','YEAR') THEN RAISE EXCEPTION 'Salary requires a currency and supported period'; END IF;
 END IF;
 IF NEW.salary_visibility AND NEW.salary_min IS NULL THEN RAISE EXCEPTION 'Public salary requires a complete range'; END IF;
 IF NEW.status='active' THEN
  IF actor_role IS DISTINCT FROM 'admin' AND current_user<>'service_role' THEN RAISE EXCEPTION 'Only Admin may publish'; END IF;
  -- Migration B: the destination rule depends on the application method. The external rule is unchanged.
  IF NEW.application_method='external' THEN
   IF NEW.application_url IS NULL OR NEW.application_url !~ '^https://[A-Za-z0-9][A-Za-z0-9.-]*\.[A-Za-z]{2,}(:[0-9]+)?([/?#][^[:space:]]*)?$' THEN RAISE EXCEPTION 'A valid HTTPS application URL is required'; END IF;
  ELSIF NOT public.careers_native_applications_enabled() THEN RAISE EXCEPTION 'Native applications are not available yet; this vacancy cannot be active';
  END IF;
  IF btrim(NEW.location_display)='' OR btrim(NEW.summary)='' OR btrim(NEW.about_opportunity)='' OR btrim(NEW.mandate)='' OR btrim(NEW.responsibilities)='' OR btrim(NEW.candidate_profile)='' OR btrim(NEW.opportunity_offers)='' OR btrim(NEW.public_company_description)='' THEN RAISE EXCEPTION 'Complete all public descriptions'; END IF;
  IF NEW.client_visibility='named' AND (NOT NEW.client_publication_approved OR coalesce(btrim(NEW.public_company_name),'')='') THEN RAISE EXCEPTION 'Named clients require separate Admin publication approval'; END IF;
  IF NEW.expires_at IS NOT NULL AND NEW.expires_at<=now() THEN RAISE EXCEPTION 'Expiration must be in the future when publishing'; END IF;
  -- All projected fields are checked for verbatim private identifiers, not just body copy.
  -- Human review is still required for aliases, paraphrases and inferential disclosures.
  IF NEW.client_visibility='confidential' AND NEW.client_id IS NOT NULL THEN
   SELECT c.* INTO internal_client FROM public.careers_clients AS c WHERE c.id=NEW.client_id;
   public_text=lower(public.careers_public_payload(NEW)::text);
   FOREACH private_value IN ARRAY ARRAY[internal_client.name,internal_client.website,internal_client.internal_notes,NEW.client_id::text,NEW.public_company_name,NEW.public_company_website,NEW.public_company_logo_url] LOOP
    IF coalesce(btrim(private_value),'')<>'' AND strpos(public_text,lower(btrim(private_value)))>0 THEN RAISE EXCEPTION 'Private client information found in approved public content or destination'; END IF;
   END LOOP;
  END IF;
  NEW.published_at=coalesce(NEW.published_at,now());
 END IF;
 NEW.updated_at=now(); NEW.updated_by=auth.uid(); RETURN NEW;
END $$;

-- 5. Application rules (Migration A). Identical to the installed function except for the passage marked "Migration B".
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
  IF NEW.source = 'web_form' AND NOT EXISTS (SELECT 1 FROM public.careers_jobs AS j WHERE j.id = NEW.job_id AND j.status = 'active' AND (j.expires_at IS NULL OR j.expires_at > now())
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
  IF NEW.status IS DISTINCT FROM OLD.status THEN NEW.status_changed_at = now(); END IF;
 END IF;
 NEW.updated_at = now(); NEW.updated_by = public.careers_actor(); RETURN NEW;
END $$;

-- 6. Stored public copies of active vacancies are rebuilt with the new allowlist (none exist on hosted today).
UPDATE public.careers_public_positions AS p SET payload = public.careers_public_payload(j) FROM public.careers_jobs AS j WHERE j.slug = p.slug AND j.status = 'active';

-- 7. Prove the end state inside the same transaction.
DO $$ DECLARE f oid := 'public.careers_native_applications_enabled()'::regprocedure; BEGIN
 IF (SELECT count(*) FROM public.careers_jobs) <> (SELECT acl::bigint FROM careers_b_before WHERE name = 'jobs')
    OR EXISTS (SELECT 1 FROM public.careers_jobs WHERE application_method <> 'external') THEN
  RAISE EXCEPTION 'An existing vacancy did not keep the external method';
 END IF;
 IF public.careers_native_applications_enabled() THEN RAISE EXCEPTION 'Native applications must be switched off'; END IF;
 IF pg_catalog.has_function_privilege('anon', f, 'EXECUTE') OR pg_catalog.has_function_privilege('public', f, 'EXECUTE')
    OR NOT pg_catalog.has_function_privilege('authenticated', f, 'EXECUTE') OR NOT pg_catalog.has_function_privilege('service_role', f, 'EXECUTE')
    OR (SELECT p.prosecdef FROM pg_catalog.pg_proc AS p WHERE p.oid = f) THEN
  RAISE EXCEPTION 'Unexpected permissions on the native applications switch';
 END IF;
 IF (SELECT count(*) FROM pg_catalog.pg_proc AS p JOIN careers_b_before AS b ON b.name = p.proname
     WHERE p.pronamespace = 'public'::regnamespace AND p.proowner = b.owner AND coalesce(p.proacl::text,'') = b.acl
       AND p.prosecdef = b.secdef AND coalesce(p.proconfig::text,'') = b.config AND p.provolatile = b.vol) <> 3 THEN
  RAISE EXCEPTION 'Owner, permissions or settings of a replaced function changed';
 END IF;
 IF NOT EXISTS (SELECT 1 FROM pg_catalog.pg_class AS c JOIN careers_b_before AS b ON b.name = 'table careers_jobs'
     WHERE c.oid = 'public.careers_jobs'::regclass AND c.relowner = b.owner AND coalesce(c.relacl::text,'') = b.acl AND c.relforcerowsecurity AND c.relrowsecurity) THEN
  RAISE EXCEPTION 'Owner, permissions or row security of careers_jobs changed';
 END IF;
 IF EXISTS (SELECT 1 FROM pg_catalog.pg_attribute AS a WHERE a.attrelid = 'public.careers_jobs'::regclass AND a.attname = 'application_method' AND a.attacl IS NOT NULL) THEN
  RAISE EXCEPTION 'Unexpected column permission on application_method';
 END IF;
 IF EXISTS (SELECT 1 FROM public.careers_public_positions AS p WHERE NOT (p.payload ? 'application_method')) THEN
  RAISE EXCEPTION 'A public vacancy copy was not rebuilt';
 END IF;
END $$;
-- ===== MIGRATION B, AS INSTALLED (native applications switched off) =====
CREATE TEMP TABLE fp_post ON COMMIT DROP AS SELECT x FROM pg_temp.fpl() AS x;
INSERT INTO ids VALUES ('fp1', pg_temp.fp());
SELECT pg_temp.test('B01', $t$  -- existing vacancies keep their behaviour and destination, untouched
 PERFORM pg_temp.eq('p', $q$select count(*)||' '||md5(coalesce(string_agg((to_jsonb(j) - 'application_method')::text, '|' order by j.id), '')) from public.careers_jobs j$q$, '{jobs0}');
 PERFORM pg_temp.eq('p', $q$select count(*) from public.careers_jobs where application_method <> 'external'$q$, '0');
 PERFORM pg_temp.eq('p', $q$select count(*)||' '||md5(coalesce(string_agg(to_jsonb(e)::text, '|' order by e.id), '')) from public.careers_job_events e$q$, '{ev0}');
 PERFORM pg_temp.eq('p', $q$select count(*)||' '||md5(coalesce(string_agg(to_jsonb(p)::text, '|' order by p.slug), '')) from (select slug, published_at, expires_at, payload - 'application_method' as payload from public.careers_public_positions) p$q$, '{pos0}');
 PERFORM pg_temp.eq('p', $q$select count(*) from public.careers_public_positions where not (payload ? 'application_method') or payload->>'application_method' <> 'external'$q$, '0');
 PERFORM pg_temp.eq('p', 'select count(*) from public.careers_applications', '{apps0}');
$t$);
SELECT pg_temp.test('B02', $t$  -- an existing published vacancy stays public with the same address
 DECLARE j jsonb := pg_temp.feed('lg-active'); BEGIN
 PERFORM pg_temp.c(jsonb_array_length(j) = 1 AND j->0->>'application_url' = 'https://example.com/apply/lg-active' AND j->0->>'application_method' = 'external', 'feed '||left(j::text,120));
 PERFORM pg_temp.c(jsonb_array_length(pg_temp.feed('lg-hold')) = 0 AND jsonb_array_length(pg_temp.feed('lg-draft-url')) = 0, 'paused or draft vacancy visible'); END;
$t$);
SELECT pg_temp.test('B03', $t$  -- existing lifecycle with saves that never mention the method (as the current editor sends them)
 PERFORM pg_temp.x('aA', $q$update public.careers_jobs set title='Fictional Role 2', application_url='https://example.com/apply/changed', status='active' where slug='rehearsal-lg-active'$q$);
 PERFORM pg_temp.c(pg_temp.feed('lg-active')->0->>'application_url' = 'https://example.com/apply/changed' AND pg_temp.jv('lg-active','application_method') = 'external', 'edit of an active existing vacancy');
 PERFORM pg_temp.x('aA', $q$update public.careers_jobs set status='on_hold' where slug='rehearsal-lg-active'$q$);
 PERFORM pg_temp.x('aA', $q$update public.careers_jobs set status='active' where slug in ('rehearsal-lg-active','rehearsal-lg-hold','rehearsal-lg-draft-url')$q$);
 PERFORM pg_temp.c(jsonb_array_length(pg_temp.feed('lg-hold')) = 1 AND jsonb_array_length(pg_temp.feed('lg-draft-url')) = 1, 'reactivation or first publication of an existing vacancy');
 PERFORM pg_temp.x('aA', $q$update public.careers_jobs set status='closed' where slug='rehearsal-lg-hold'$q$);
 PERFORM pg_temp.f('aA', $q$update public.careers_jobs set status='active', location_display='Mexico', summary='S', about_opportunity='A', mandate='M', responsibilities='R', candidate_profile='P', opportunity_offers='O', public_company_description='D' where slug='rehearsal-lg-draft-nourl'$q$, 'A valid HTTPS application URL is required');
 PERFORM pg_temp.x('aE', $q$update public.careers_jobs set summary='Edited by the editor', application_url='https://example.com/apply/editor' where slug='rehearsal-lg-draft-nourl'$q$);
 PERFORM pg_temp.c(pg_temp.jv('lg-draft-nourl','application_method') = 'external', 'editor save changed the method');
$t$);
SELECT pg_temp.test('B04', $t$  -- new vacancies are native unless stated otherwise
 PERFORM pg_temp.x('aA', $q$insert into public.careers_jobs(slug,title) values('rehearsal-new-admin','New')$q$);
 PERFORM pg_temp.x('aE', $q$insert into public.careers_jobs(slug,title) values('rehearsal-new-editor','New')$q$);
 PERFORM pg_temp.x('s', $q$insert into public.careers_jobs(slug,title) values('rehearsal-new-backend','New')$q$);
 PERFORM pg_temp.eq('p', $q$select string_agg(application_method||':'||coalesce(application_url,'<null>'), ',') from public.careers_jobs where slug like 'rehearsal-new-%'$q$, 'native:<null>,native:<null>,native:<null>');
 PERFORM pg_temp.eq('p', $q$select column_default from information_schema.columns where table_schema='public' and table_name='careers_jobs' and column_name='application_method'$q$, $q$'native'::text$q$);
$t$);
SELECT pg_temp.test('B05', $t$  -- only the two methods exist
 PERFORM pg_temp.f('aA', $q$update public.careers_jobs set application_method='email' where slug='rehearsal-new-admin'$q$, 'careers_jobs_application_method_check');
 PERFORM pg_temp.f('aA', $q$update public.careers_jobs set application_method='' where slug='rehearsal-new-admin'$q$, 'careers_jobs_application_method_check');
 PERFORM pg_temp.f('aA', $q$update public.careers_jobs set application_method='Native' where slug='rehearsal-new-admin'$q$, 'careers_jobs_application_method_check');
 PERFORM pg_temp.f('aA', $q$update public.careers_jobs set application_method=null where slug='rehearsal-new-admin'$q$, 'null value');
 PERFORM pg_temp.f('s', $q$insert into public.careers_jobs(slug,title,application_method) values('rehearsal-bad-method','Bad','both')$q$, 'careers_jobs_application_method_check');
$t$);
SELECT pg_temp.test('B06', $t$  -- a native vacancy never stores an external address
 DECLARE r text; BEGIN FOREACH r IN ARRAY ARRAY['aA','aE','s'] LOOP
  PERFORM pg_temp.c(pg_temp.bj(r, 'native-url-'||lower(r), 'native', 'https://example.com/apply') LIKE '%A native vacancy cannot carry an external application URL%', 'insert native with address as '||r);
  PERFORM pg_temp.c(pg_temp.bj(r, 'default-url-'||lower(r), '', 'https://example.com/apply') LIKE '%A native vacancy cannot carry an external application URL%', 'insert default method with address as '||r);
 END LOOP; END;
 PERFORM pg_temp.f('aA', $q$update public.careers_jobs set application_url='https://example.com/apply' where slug='rehearsal-new-admin'$q$, 'A native vacancy cannot carry an external application URL');
 PERFORM pg_temp.f('aE', $q$update public.careers_jobs set application_url='' where slug='rehearsal-new-editor'$q$, 'A native vacancy cannot carry an external application URL');
 PERFORM pg_temp.f('s', $q$update public.careers_jobs set application_url='https://example.com/apply' where slug='rehearsal-new-backend'$q$, 'A native vacancy cannot carry an external application URL');
 PERFORM pg_temp.eq('p', $q$select count(*) from public.careers_jobs where application_method='native' and application_url is not null$q$, '0');
$t$);
SELECT pg_temp.test('B07', $t$  -- external destinations: same address rule as before
 DECLARE u text; BEGIN
 PERFORM pg_temp.c(pg_temp.bj('aA', 'ext', 'external', '') = '', 'external draft without address');
 PERFORM pg_temp.f('aA', $q$update public.careers_jobs set status='active' where slug='rehearsal-ext'$q$, 'A valid HTTPS application URL is required');
 FOREACH u IN ARRAY ARRAY['http://example.com/apply','javascript:alert(1)','https://example','https://exa mple.com/a','ftp://example.com/a','//example.com/a','https://','mailto:a@example.com',''] LOOP
  PERFORM pg_temp.f('aA', format($q$update public.careers_jobs set application_url=%L, status='active' where slug='rehearsal-ext'$q$, u), 'A valid HTTPS application URL is required'); END LOOP;
 PERFORM pg_temp.x('aA', $q$update public.careers_jobs set application_url='https://example.com/apply?ref=1', status='active' where slug='rehearsal-ext'$q$);
 PERFORM pg_temp.c(pg_temp.feed('ext')->0->>'application_url' = 'https://example.com/apply?ref=1' AND pg_temp.feed('ext')->0->>'application_method' = 'external', 'external vacancy not published as expected');
 PERFORM pg_temp.f('aA', $q$update public.careers_jobs set application_url=null where slug='rehearsal-ext'$q$, 'A valid HTTPS application URL is required');
 END;
$t$);
SELECT pg_temp.test('B08', $t$  -- a native vacancy cannot be published while native applications are switched off
 DECLARE r text; BEGIN
 PERFORM pg_temp.c(pg_temp.bj('aA', 'nat', 'native', '') = '', 'native draft');
 PERFORM pg_temp.eq('aA', 'select public.careers_native_applications_enabled()::text', 'false');
 FOREACH r IN ARRAY ARRAY['aA','s'] LOOP PERFORM pg_temp.f(r, $q$update public.careers_jobs set status='active' where slug='rehearsal-nat'$q$, 'Native applications are not available yet'); END LOOP;
 PERFORM pg_temp.f('aE', $q$update public.careers_jobs set status='active' where slug='rehearsal-nat'$q$, 'Editors can only manage Draft content');
 PERFORM pg_temp.f('aA', $q$insert into public.careers_jobs(slug,title,status) values('rehearsal-nat-direct','Direct','active')$q$, 'Create as Draft');
 PERFORM pg_temp.x('aA', $q$update public.careers_jobs set status='on_hold' where slug='rehearsal-nat'$q$);
 PERFORM pg_temp.f('aA', $q$update public.careers_jobs set status='active' where slug='rehearsal-nat'$q$, 'Native applications are not available yet');
 PERFORM pg_temp.x('aA', $q$update public.careers_jobs set status='draft' where slug='rehearsal-nat'$q$);
 PERFORM pg_temp.c(jsonb_array_length(pg_temp.feed('nat')) = 0, 'native vacancy is public');
 PERFORM pg_temp.eq('p', $q$select count(*) from public.careers_public_positions where payload->>'application_method' = 'native'$q$, '0');
 PERFORM pg_temp.eq('p', $q$select count(*) from public.careers_jobs where application_method='native' and (status='active' or published_at is not null)$q$, '0');
 END;
$t$);
SELECT pg_temp.test('B09', $t$  -- switching between methods
 PERFORM pg_temp.c(pg_temp.bj('aA', 'sw', 'external', 'https://example.com/apply/sw') = '', 'external draft');
 PERFORM pg_temp.f('aA', $q$update public.careers_jobs set application_method='native' where slug='rehearsal-sw'$q$, 'A native vacancy cannot carry an external application URL');
 PERFORM pg_temp.x('aA', $q$update public.careers_jobs set application_method='native', application_url=null where slug='rehearsal-sw'$q$);
 PERFORM pg_temp.x('aA', $q$update public.careers_jobs set application_method='external' where slug='rehearsal-sw'$q$);
 PERFORM pg_temp.f('aA', $q$update public.careers_jobs set status='active' where slug='rehearsal-sw'$q$, 'A valid HTTPS application URL is required');
 PERFORM pg_temp.x('aA', $q$update public.careers_jobs set application_method='native' where slug='rehearsal-sw'$q$);
 PERFORM pg_temp.x('aA', $q$update public.careers_jobs set application_method='external', application_url='https://example.com/apply/sw2', status='active' where slug='rehearsal-sw'$q$);
 PERFORM pg_temp.sv('sw_first', 'p', $q$select published_at from public.careers_jobs where slug='rehearsal-sw'$q$);
 -- active external -> native is refused while native applications are off; the vacancy stays public and unchanged
 PERFORM pg_temp.f('aA', $q$update public.careers_jobs set application_method='native', application_url=null where slug='rehearsal-sw'$q$, 'Native applications are not available yet');
 PERFORM pg_temp.f('s', $q$update public.careers_jobs set application_method='native', application_url=null where slug='rehearsal-sw'$q$, 'Native applications are not available yet');
 PERFORM pg_temp.c(pg_temp.feed('sw')->0->>'application_url' = 'https://example.com/apply/sw2' AND pg_temp.jv('sw','application_method') = 'external', 'refused switch altered the vacancy');
 -- a paused vacancy may be set to native, but then cannot be reactivated; back to external it can, with its first publication date kept
 PERFORM pg_temp.x('aA', $q$update public.careers_jobs set status='on_hold', application_method='native', application_url=null where slug='rehearsal-sw'$q$);
 PERFORM pg_temp.f('aA', $q$update public.careers_jobs set status='active' where slug='rehearsal-sw'$q$, 'Native applications are not available yet');
 PERFORM pg_temp.x('aA', $q$update public.careers_jobs set status='active', application_method='external', application_url='https://example.com/apply/sw3' where slug='rehearsal-sw'$q$);
 PERFORM pg_temp.eq('p', $q$select published_at from public.careers_jobs where slug='rehearsal-sw'$q$, '{sw_first}');
$t$);
SELECT pg_temp.test('B10', $t$  -- Admin, Editor, signed-in outsider and anonymous permissions
 PERFORM pg_temp.c(pg_temp.bj('aE', 'ed', 'external', 'https://example.com/apply/ed') = '', 'editor creates an external draft');
 PERFORM pg_temp.x('aE', $q$update public.careers_jobs set application_method='native', application_url=null where slug='rehearsal-ed'$q$);
 PERFORM pg_temp.x('aE', $q$update public.careers_jobs set application_method='external', application_url='https://example.com/apply/ed' where slug='rehearsal-ed'$q$);
 PERFORM pg_temp.f('aE', $q$update public.careers_jobs set status='active' where slug='rehearsal-ed'$q$, 'Editors can only manage Draft content');
 PERFORM pg_temp.eq('aE', $q$with u as (update public.careers_jobs set application_method='native', application_url=null where slug='rehearsal-sw' returning 1) select count(*) from u$q$, '0');
 PERFORM pg_temp.eq('aO', $q$with u as (update public.careers_jobs set application_method='native', application_url=null where slug='rehearsal-ed' returning 1) select count(*) from u$q$, '0');
 PERFORM pg_temp.eq('aL', $q$select count(*) from public.careers_jobs where slug='rehearsal-ed'$q$, '1');
 PERFORM pg_temp.x('p', $q$update public.careers_admin_users set active=false where user_id='{L}'$q$);
 PERFORM pg_temp.eq('aL', $q$select count(*) from public.careers_jobs$q$, '0');
 PERFORM pg_temp.f('aL', $q$insert into public.careers_jobs(slug,title,application_method) values('rehearsal-leaver','Bad','external')$q$, '');
 PERFORM pg_temp.x('p', $q$update public.careers_admin_users set active=true where user_id='{L}'$q$);
 PERFORM pg_temp.eq('aO', 'select count(*) from public.careers_jobs', '0');
 PERFORM pg_temp.f('aO', $q$insert into public.careers_jobs(slug,title,application_method) values('rehearsal-outsider-b','Bad','external')$q$, '');
 PERFORM pg_temp.f('n', 'select application_method from public.careers_jobs', 'permission denied');
 PERFORM pg_temp.f('n', $q$update public.careers_jobs set application_method='native'$q$, 'permission denied');
 PERFORM pg_temp.f('n', $q$insert into public.careers_jobs(slug,title,application_method) values('rehearsal-anon','Bad','external')$q$, 'permission denied');
 PERFORM pg_temp.f('n', 'select public.careers_native_applications_enabled()', 'permission denied');
 PERFORM pg_temp.f('n', 'select public.careers_public_payload(j) from public.careers_jobs j', 'permission denied');
 PERFORM pg_temp.eq('aO', 'select public.careers_native_applications_enabled()::text', 'false');
 PERFORM pg_temp.eq('p', $q$select has_function_privilege('anon','public.careers_native_applications_enabled()','EXECUTE')::text||has_function_privilege('public','public.careers_native_applications_enabled()','EXECUTE')::text$q$, 'falsefalse');
$t$);
SELECT pg_temp.test('B11', $t$  -- nobody reaching the database through the API can switch native applications on
 DECLARE r text; q text; BEGIN FOREACH r IN ARRAY ARRAY['n','aO','aE','aA','s'] LOOP
  FOREACH q IN ARRAY ARRAY[$q$create or replace function public.careers_native_applications_enabled() returns boolean language sql stable set search_path = pg_catalog as 'select true'$q$,
   'alter function public.careers_native_applications_enabled() owner to '||CASE left(r,1) WHEN 'n' THEN 'anon' WHEN 's' THEN 'service_role' ELSE 'authenticated' END,
   'drop function public.careers_native_applications_enabled()', 'alter function public.careers_native_applications_enabled() rename to careers_off'] LOOP
   PERFORM pg_temp.f(r, q, ''); END LOOP; END LOOP; END;
 PERFORM pg_temp.eq('p', 'select public.careers_native_applications_enabled()::text', 'false');
 PERFORM pg_temp.eq('p', $q$select pg_get_userbyid(proowner)||' '||prosecdef||' '||provolatile::text||' '||coalesce(proconfig::text,'') from pg_proc where oid='public.careers_native_applications_enabled()'::regprocedure$q$, current_user||' false s {search_path=pg_catalog}');
 PERFORM pg_temp.eq('p', $q$select count(*) from pg_proc where proname='careers_native_applications_enabled'$q$, '1');
$t$);
SELECT pg_temp.test('B12', $t$  -- no web application can be recorded while native applications are off, whatever the vacancy
 DECLARE j text; BEGIN PERFORM pg_temp.cand('c');
 PERFORM pg_temp.sv('jx', 'p', $q$select id from public.careers_jobs where slug='rehearsal-lg-active'$q$); PERFORM pg_temp.sv('jn', 'p', $q$select id from public.careers_jobs where slug='rehearsal-nat'$q$);
 PERFORM pg_temp.sv('jh', 'p', $q$select id from public.careers_jobs where slug='rehearsal-lg-hold'$q$);
 FOREACH j IN ARRAY ARRAY['jx','jn','jh'] LOOP
  PERFORM pg_temp.f('s', format($q$insert into public.careers_applications(job_id,candidate_id) values('{%s}','{c}')$q$, j), 'not accepting applications');
  PERFORM pg_temp.f('s', format($q$insert into public.careers_applications(job_id,candidate_id,source) values('{%s}','{c}','web_form')$q$, j), 'not accepting applications'); END LOOP;
 FOREACH j IN ARRAY ARRAY['aA','aE','aO','n'] LOOP PERFORM pg_temp.f(j, $q$insert into public.careers_applications(job_id,candidate_id) values('{jx}','{c}')$q$, ''); END LOOP;
 -- unchanged Migration A behaviour: records entered by other routes are not web applications and are not affected by the method
 PERFORM pg_temp.x('s', $q$insert into public.careers_applications(job_id,candidate_id,source) values('{jx}','{c}','manual')$q$);
 PERFORM pg_temp.x('s', $q$insert into public.careers_applications(job_id,candidate_id,source) values('{jh}','{c}','historical_import')$q$);
 PERFORM pg_temp.eq('p', $q$select count(*) from public.careers_applications where source='web_form'$q$, '0');
 END;
$t$);
SELECT pg_temp.test('B13', $t$  -- confidentiality and the public allowlist
 DECLARE k text; BEGIN
 PERFORM pg_temp.eq('p', $q$select string_agg(k, ',' order by k) from jsonb_object_keys((select payload from public.careers_public_positions where slug='rehearsal-lg-active')) k$q$,
  'about_opportunity,application_instructions,application_method,application_url,candidate_profile,city,country,employment_type,expires_at,function,industry,location_display,mandate,opportunity_offers,public_company_description,public_company_logo_url,public_company_name,public_company_website,published_at,reference,remote_eligibility,responsibilities,salary_currency,salary_max,salary_min,salary_notes,salary_period,seniority,slug,state_region,summary,title,work_model');
 -- what a native vacancy would publish: no address at all
 PERFORM pg_temp.eq('aA', $q$select (public.careers_public_payload(j)->>'application_method')||' '||coalesce(public.careers_public_payload(j)->>'application_url','<null>')||' '||(public.careers_public_payload(j) ? 'client_id')::text from public.careers_jobs j where slug='rehearsal-nat'$q$, 'native <null> false');
 -- a confidential client's name still cannot leave through the external address, and named clients still need approval
 PERFORM pg_temp.c(pg_temp.bj('aA', 'conf', 'external', 'https://example.com/apply') = '', 'confidential draft');
 PERFORM pg_temp.x('aA', $q$update public.careers_jobs set client_id='{CL}' where slug='rehearsal-conf'$q$);
 PERFORM pg_temp.f('aA', $q$update public.careers_jobs set application_url='https://secret.example/apply', status='active' where slug='rehearsal-conf'$q$, 'Private client information found');
 PERFORM pg_temp.f('aA', $q$update public.careers_jobs set application_instructions='Apply to Secret Client', status='active' where slug='rehearsal-conf'$q$, 'Private client information found');
 PERFORM pg_temp.x('aA', $q$update public.careers_jobs set status='active' where slug='rehearsal-conf'$q$);
 PERFORM pg_temp.c(position('secret' in lower(pg_temp.feed('conf')::text)) = 0 AND position(pg_temp.sub('{CL}') in pg_temp.feed('conf')::text) = 0, 'confidential value in the public feed');
 PERFORM pg_temp.x('aA', $q$update public.careers_jobs set status='on_hold', client_visibility='named', public_company_name='Named Fictional' where slug='rehearsal-conf'$q$);
 PERFORM pg_temp.f('aA', $q$update public.careers_jobs set status='active' where slug='rehearsal-conf'$q$, 'Named clients require separate Admin publication approval');
 PERFORM pg_temp.f('aE', $q$update public.careers_jobs set client_visibility='named', application_method='native', application_url=null where slug='rehearsal-ed'$q$, 'Only Admin may change sensitive confidentiality settings');
 -- anonymous visitors still reach vacancies only through the public function
 FOREACH k IN ARRAY ARRAY['careers_jobs','careers_public_positions','careers_clients','careers_applications'] LOOP PERFORM pg_temp.f('n', 'select * from public.'||k, 'permission denied'); END LOOP;
 END;
$t$);
SELECT pg_temp.test('B14', $t$  -- history
 PERFORM pg_temp.sv('jed', 'p', $q$select id from public.careers_jobs where slug='rehearsal-ed'$q$);
 PERFORM pg_temp.sv('n0', 'p', $q$select count(*)||','||count(*) filter (where event_type='updated' and actor_user_id='{A}') from public.careers_job_events where job_id='{jed}'$q$);
 PERFORM pg_temp.x('aA', $q$update public.careers_jobs set application_method='native', application_url=null where slug='rehearsal-ed'$q$);
 PERFORM pg_temp.eq('p', $q$select (count(*) - split_part('{n0}',',',1)::int)||','||(count(*) filter (where event_type='updated' and actor_user_id='{A}') - split_part('{n0}',',',2)::int) from public.careers_job_events where job_id='{jed}'$q$, '1,1');
 PERFORM pg_temp.f('aA', $q$update public.careers_job_events set event_type='forged' where job_id='{jed}'$q$, 'permission denied');
 PERFORM pg_temp.f('aA', $q$delete from public.careers_job_events where job_id='{jed}'$q$, 'permission denied');
$t$);
SELECT pg_temp.test('B15', $t$  -- structure: exactly the intended objects changed, nothing else
 DECLARE gone text; added text; BEGIN
 SELECT coalesce(string_agg(regexp_replace(x, ' src=.*$', ''), ' | ' ORDER BY x COLLATE "C"), '') INTO gone FROM (SELECT x FROM fp_pre EXCEPT SELECT x FROM fp_post) q;
 SELECT coalesce(string_agg(regexp_replace(x, ' src=.*$', ''), ' | ' ORDER BY x COLLATE "C"), '') INTO added FROM (SELECT x FROM fp_post EXCEPT SELECT x FROM fp_pre) q;
 PERFORM pg_temp.c((SELECT count(*) FROM (SELECT x FROM fp_pre EXCEPT SELECT x FROM fp_post) q) = 3 AND gone ~ '^f public\.careers_public_payload\(.* \| f public\.careers_validate_application\(\).* \| f public\.careers_validate_job\(\)', 'lines removed: '||gone);
 PERFORM pg_temp.c((SELECT count(*) FROM (SELECT x FROM fp_post EXCEPT SELECT x FROM fp_pre) q) = 7, 'lines added: '||added);
 -- the three replaced functions differ in their text only (owner, permissions, security mode, volatility and settings identical)
 PERFORM pg_temp.c((SELECT count(*) FROM (SELECT regexp_replace(x, ' src=.*$', '') FROM fp_pre WHERE x LIKE 'f %' INTERSECT SELECT regexp_replace(x, ' src=.*$', '') FROM fp_post WHERE x LIKE 'f %') q) = (SELECT count(*) FROM fp_pre WHERE x LIKE 'f %'), 'a function changed beyond its text');
 PERFORM pg_temp.c(added ~ 'c careers_jobs application_method text notnull=true acl= default=''native''::text' AND added ~ 'k careers_jobs careers_jobs_application_method_check true' AND added ~ 'k careers_jobs careers_jobs_native_without_url_check true'
  AND added ~ ('f public\.careers_native_applications_enabled\(\) returns boolean owner='||current_user||' acl=[^ ]* definer=false volatility=s config=\{search_path=pg_catalog\}'), 'unexpected new lines: '||added);
 PERFORM pg_temp.eq('p', $q$select string_agg(coalesce(r.rolname,'PUBLIC'), ',' order by coalesce(r.rolname,'PUBLIC')) from pg_proc p cross join lateral aclexplode(p.proacl) a left join pg_roles r on r.oid=a.grantee where p.oid='public.careers_native_applications_enabled()'::regprocedure and r.rolname is distinct from current_user$q$, 'authenticated,service_role');
 PERFORM pg_temp.eq('p', $q$select concat_ws(',', (select count(*) from pg_class where relnamespace='public'::regnamespace and relkind='r'), (select count(*) from pg_proc where pronamespace='public'::regnamespace) - 1,
   (select count(*) from pg_policy), (select count(*) from pg_trigger where not tgisinternal), (select count(*) from pg_index i join pg_class c on c.oid=i.indrelid where c.relnamespace='public'::regnamespace), (select count(*) from pg_roles), (select count(*) from pg_auth_members))$q$, '{cnt0}');
 PERFORM pg_temp.info('fingerprint before the migration '||pg_temp.sub('{fp0}')||'; immediately after '||pg_temp.sub('{fp1}')||'; search_path '||pg_temp.sub('{sp}'));
 PERFORM pg_temp.info('lines removed: '||gone); PERFORM pg_temp.info('lines added: '||added);
 END;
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
 PERFORM pg_temp.app('a');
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
 PERFORM pg_temp.x('s', $q${U}inspection_status='passed', inspection_engine='pdf-structure-v1' where id='{d}'$q$);
 FOREACH s IN ARRAY ARRAY[$q$'pending'$q$, $q$'infected', scan_engine='clamav'$q$, $q$'failed'$q$] LOOP
  PERFORM pg_temp.f('s', $q${U}bucket='careers-cv', scan_status=$q$||s||$q$, released_at=now() where id='{d}'$q$, 'violates check constraint'); END LOOP;
 PERFORM pg_temp.f('s', $q${U}{REL} where id='{d}'$q$, 'violates check constraint');
 PERFORM pg_temp.x('s', $q${U}scan_status='clean', scan_engine='clamav' where id='{d}'$q$);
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
  'careers_app_audit:sync_careers_app_audit_writer,careers_public_jobs:sync_careers_public_reader,careers_role:sync_careers_role_reader,careers_sync_public_and_audit:sync_careers_audit_writer');
 FOREACH t IN ARRAY ARRAY['careers_candidates','careers_applications','careers_application_documents','careers_consents','careers_application_notes'] LOOP
  PERFORM pg_temp.eq('p', format($q$select has_table_privilege('sync_careers_app_audit_writer','public.%s','SELECT')::text$q$, t), 'false'); END LOOP; END;
 PERFORM pg_temp.eq('p', $q$select string_agg(table_name||':'||privilege_type, ',') from information_schema.role_table_grants where grantee='sync_careers_app_audit_writer'$q$, 'careers_application_events:INSERT');
 PERFORM pg_temp.eq('p', $q$select count(*) from pg_proc p where p.pronamespace='public'::regnamespace and proname like 'careers_%' and (proconfig is null or not 'search_path=pg_catalog' = any(proconfig))$q$, '0');
 PERFORM pg_temp.eq('p', $q$select count(*) from pg_proc p where p.pronamespace='public'::regnamespace and proname in ('careers_validate_application','careers_validate_candidate','careers_stamp_staff_row','careers_block_change','careers_guard_note','careers_app_audit','careers_apply_limit_hit','careers_apply_limits_purge','careers_actor','careers_guard_document','careers_guard_download_grant','careers_job_start','careers_job_finish') and (has_function_privilege('anon', p.oid, 'EXECUTE') or has_function_privilege('public', p.oid, 'EXECUTE'))$q$, '0');
$t$);
SELECT pg_temp.test('27', $t$
 DECLARE s text; BEGIN PERFORM pg_temp.app('a'); PERFORM pg_temp.doc('d', 'a', 1);
 PERFORM pg_temp.x('s', $q${U}scan_status='failed', scan_attempts=6 where id='{d}'$q$);
 PERFORM pg_temp.f('s', $q${U}scan_status='clean', scan_engine='clamav' where id='{d}'$q$, 'A scan verdict is final');
 PERFORM pg_temp.f('s', $q${U}{REL} where id='{d}'$q$, 'violates check constraint');
 PERFORM pg_temp.f('s', $q${U}backed_up_at=now() where id='{d}'$q$, 'violates check constraint');
 PERFORM pg_temp.x('s', $q${U}scan_status='pending' where id='{d}'$q$);
 PERFORM pg_temp.f('s', $q${U}scan_attempts=0 where id='{d}'$q$, 'Scan attempts cannot be reset');
 PERFORM pg_temp.f('s', $q${U}scan_attempts=13 where id='{d}'$q$, 'violates check constraint');
 PERFORM pg_temp.x('s', $q${U}scan_status='infected', scan_engine='clamav' where id='{d}'$q$);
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
 PERFORM pg_temp.x('s', $q${U}scan_status='clean', scan_engine='clamav' where id='{d}'$q$);
 PERFORM pg_temp.f('s', pg_temp.gq('d','a','A','1'), 'Only a clean, released document');
 PERFORM pg_temp.x('s', $q${U}inspection_status='passed', inspection_engine='pdf-structure-v1' where id='{d}'$q$);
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
 PERFORM pg_temp.eq('aE', pg_temp.use('g'), '{g}');
 PERFORM pg_temp.eq('s', ev, 'cv_download_authorized:{E},cv_download_started:{E}');
 PERFORM pg_temp.f('aE', pg_temp.use('g'), 'can be used once');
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
  IF i <> 'pending' THEN PERFORM pg_temp.x('s', format($q${U}inspection_status='%s', inspection_engine='pdf-structure-v1' where id='{d}'$q$, i)); END IF;
  IF s <> 'pending' THEN PERFORM pg_temp.x('s', format($q${U}scan_status='%s'%s where id='{d}'$q$, s, CASE WHEN s <> 'failed' THEN $q$, scan_engine='clamav'$q$ ELSE '' END)); END IF;
  IF i = 'passed' AND s = 'clean' THEN PERFORM pg_temp.x('s', $q${U}{REL} where id='{d}'$q$); PERFORM pg_temp.c(true);
  ELSE PERFORM pg_temp.f('s', $q${U}{REL} where id='{d}'$q$, 'violates check constraint'); PERFORM pg_temp.f('p', $q${U}{REL} where id='{d}'$q$, 'violates check constraint'); END IF;
 END LOOP; END LOOP; END;
 PERFORM pg_temp.app('a'); PERFORM pg_temp.doc('d', 'a', 30);
 PERFORM pg_temp.x('s', $q${U}inspection_status='rejected', inspection_engine='pdf-structure-v1' where id='{d}'$q$);
 PERFORM pg_temp.f('s', $q${U}inspection_status='passed', scan_status='clean', scan_engine='clamav', {REL} where id='{d}'$q$, 'An inspection result is final');
 PERFORM pg_temp.f('s', $q${U}inspected_at=now()-interval '1 day' where id='{d}'$q$, 'An inspection result is final');
 PERFORM pg_temp.app('a'); PERFORM pg_temp.doc('d', 'a', 31);
 PERFORM pg_temp.x('s', $q${U}inspection_status='passed', inspection_engine='pdf-structure-v1', scan_status='clean', scan_engine='clamav', deleted_at=now() where id='{d}'$q$);
 PERFORM pg_temp.f('s', $q${U}{REL} where id='{d}'$q$, 'A deleted document cannot be released');
$t$);
SELECT pg_temp.test('35', $t$
 PERFORM pg_temp.rel('a', 40); PERFORM pg_temp.sv('g', 's', pg_temp.gq('a_d','a','L','a'));
 PERFORM pg_temp.x('p', $q$update public.careers_admin_users set active=false where user_id='{L}'$q$);
 PERFORM pg_temp.eq('aL', pg_temp.use('g'), '');
 PERFORM pg_temp.f('pL', pg_temp.use('g'), 'usable by active Careers staff only');
 PERFORM pg_temp.eq('s', $q$select (used_at is null)::text from public.careers_download_grants where id='{g}'$q$, 'true');
 PERFORM pg_temp.f('s', pg_temp.gq('a_d','a','L','b'), 'active Careers staff only');
 PERFORM pg_temp.x('p', $q$update public.careers_admin_users set active=true where user_id='{L}'$q$);
$t$);
SELECT pg_temp.test('36', $t$
 PERFORM pg_temp.rel('a', 41); PERFORM pg_temp.sv('g', 's', pg_temp.gq('a_d','a','E','c'));
 PERFORM pg_temp.x('s', $q${U}deleted_at=now() where id='{a_d}'$q$);
 PERFORM pg_temp.f('aE', pg_temp.use('g'), 'Only a clean, released document');
 PERFORM pg_temp.eq('s', $q$select (used_at is null)::text from public.careers_download_grants where id='{g}'$q$, 'true');
$t$);
SELECT pg_temp.test('37', $t$
 PERFORM pg_temp.rel('a', 42); PERFORM pg_temp.sv('g', 's', pg_temp.gq('a_d','a','E','d'));
 PERFORM pg_temp.eq('aA', pg_temp.use('g'), ''); PERFORM pg_temp.eq('aO', pg_temp.use('g'), '');
 PERFORM pg_temp.f('n', pg_temp.use('g'), 'permission denied');
 PERFORM pg_temp.f('s', pg_temp.use('g'), 'permission denied'); PERFORM pg_temp.f('sE', pg_temp.use('g'), 'permission denied');
 PERFORM pg_temp.f('pA', pg_temp.use('g'), 'only by the staff member it was issued to'); PERFORM pg_temp.f('p', pg_temp.use('g'), 'only by the staff member it was issued to');
 PERFORM pg_temp.eq('s', $q$select (used_at is null)::text from public.careers_download_grants where id='{g}'$q$, 'true');
 PERFORM pg_temp.eq('s', $q$select count(*) from public.careers_application_events where application_id='{a}' and event_type='cv_download_started'$q$, '0');
 PERFORM pg_temp.eq('aE', pg_temp.use('g'), '{g}');
$t$);
SELECT pg_temp.test('38', $t$
 PERFORM pg_temp.rel('a', 43); PERFORM pg_temp.sv('g', 's', pg_temp.gq('a_d','a','A','e','5 milliseconds')); PERFORM pg_sleep(0.05);
 PERFORM pg_temp.f('aA', pg_temp.use('g'), 'has expired');
 PERFORM pg_temp.eq('s', $q$select (used_at is null)::text from public.careers_download_grants where id='{g}'$q$, 'true');
$t$);
SELECT pg_temp.test('39', $t$
 PERFORM pg_temp.ne('20 parallel uses of one grant NOT EXECUTED: a rolled-back transaction is one session and its rows are invisible to other sessions; single-session reuse is refused in test 29');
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
 PERFORM pg_temp.x('s', $q$update public.careers_applications set status='withdrawn', anonymized_at=now(), submitted_first_name=null, submitted_email=null where id='{a}'$q$);
 PERFORM pg_temp.eq('s', $q${EV} application_id='{a}' and event_type<>'submitted'$q$, 'anonymized,match_confirmed,status_changed,status_changed');
 PERFORM pg_temp.app('b'); PERFORM pg_temp.doc('d', 'b', 50);
 PERFORM pg_temp.x('s', $q${U}inspection_status='passed', inspection_engine='pdf-structure-v1', scan_status='clean', scan_engine='clamav', {REL} where id='{d}'$q$);
 PERFORM pg_temp.eq('s', $q${EV} application_id='{b}' and event_type like 'document_%'$q$, 'document_inspection_passed,document_received,document_released,document_scan_clean');
 PERFORM pg_temp.app('k'); PERFORM pg_temp.doc('d3', 'k', 51);
 PERFORM pg_temp.x('s', $q${U}inspection_status='rejected', inspection_engine='pdf-structure-v1', deleted_at=now() where id='{d3}'$q$);
 PERFORM pg_temp.eq('s', $q${EV} application_id='{k}' and event_type like 'document_%'$q$, 'document_deleted,document_inspection_rejected,document_received');
 PERFORM pg_temp.eq('s', $q$select detail->>'engine' from public.careers_application_events where application_id='{k}' and event_type='document_inspection_rejected'$q$, 'pdf-structure-v1');
 PERFORM pg_temp.cand('gone', 'gone@example.invalid'); PERFORM pg_temp.cand('tg', 'target@example.invalid');
 PERFORM pg_temp.x('s', $q$update public.careers_candidates set anonymized_at=now(), merged_into='{tg}', first_name=null, last_name=null, email=null, phone=null where id='{gone}'$q$);
 PERFORM pg_temp.eq('s', $q${EV} candidate_id='{gone}' and event_type<>'candidate_created'$q$, 'candidate_anonymized,candidate_merged,candidate_updated');
 PERFORM pg_temp.eq('s', $q$select (lower(string_agg(detail::text, ' ')) ~ 'example\.invalid|ana|ficticia|0000-0000')::text from public.careers_application_events where candidate_id='{gone}' or application_id in ('{a}','{b}','{k}')$q$, 'false');
$t$);
SELECT pg_temp.test('42', $t$
 DECLARE r text; red text := $q$update public.careers_application_notes set body='%s' where id='{n}'$q$; BEGIN PERFORM pg_temp.app('a');
 PERFORM pg_temp.sv('n', 'aE', $q$insert into public.careers_application_notes(application_id,body) values('{a}','Fictional private remark about Ana') returning id$q$);
 PERFORM pg_temp.f('s', format(red, '[redacted]'), 'append-only'); PERFORM pg_temp.f('s', format(red, 'rewritten by the backend'), 'append-only');
 PERFORM pg_temp.x('s', $q$update public.careers_applications set anonymized_at=now(), submitted_first_name=null, submitted_last_name=null, submitted_email=null where id='{a}'$q$);
 PERFORM pg_temp.f('s', format(red, '[redacted]'), 'append-only');
 PERFORM pg_temp.x('s', $q$insert into public.careers_erasure_log(application_id,scope,reason) values('{a}','documents_deleted','retention')$q$);
 PERFORM pg_temp.f('s', format(red, '[redacted]'), 'append-only');
 PERFORM pg_temp.x('s', $q$insert into public.careers_erasure_log(application_id,scope,reason) values('{a}','full','data_request')$q$);
 PERFORM pg_temp.f('s', format(red, 'rewritten by the backend'), 'append-only'); PERFORM pg_temp.f('s', format(red, ''), 'append-only');
 FOREACH r IN ARRAY ARRAY['aA','aE'] LOOP PERFORM pg_temp.f(r, format(red, '[redacted]'), 'permission denied'); END LOOP;
 PERFORM pg_temp.f('p', format(red, '[redacted]'), 'append-only');
 PERFORM pg_temp.f('s', $q$update public.careers_application_notes set body='[redacted]', author_user_id='{A}' where id='{n}'$q$, 'permission denied');
 PERFORM pg_temp.x('s', format(red, '[redacted]'));
 PERFORM pg_temp.eq('s', $q$select body||'|'||author_user_id from public.careers_application_notes where id='{n}'$q$, '[redacted]|{E}');
 PERFORM pg_temp.f('s', format(red, '[redacted]'), 'append-only'); END;
 PERFORM pg_temp.eq('s', $q${EV} application_id='{a}' and event_type like 'note_%'$q$, 'note_added,note_redacted');
 PERFORM pg_temp.eq('s', $q$select (lower(string_agg(detail::text, ' ')) like '%remark%')::text from public.careers_application_events where application_id='{a}'$q$, 'false');
 PERFORM pg_temp.app('b');
 PERFORM pg_temp.sv('n2', 'aA', $q$insert into public.careers_application_notes(application_id,body) values('{b}','Another fictional note') returning id$q$);
 PERFORM pg_temp.f('s', $q$update public.careers_application_notes set body='[redacted]' where id='{n2}'$q$, 'append-only');
$t$);
-- ===== EXISTING CAREERS FUNCTIONALITY WITH MIGRATION A IN PLACE (the 12 earlier tests, E01-E12) =====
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
  'careers_public_jobs:sync_careers_public_reader,careers_role:sync_careers_role_reader,careers_sync_public_and_audit:sync_careers_audit_writer');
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
 PERFORM pg_temp.eq('p', $q$select count(*) from pg_attribute a join pg_class c on c.oid=a.attrelid cross join lateral aclexplode(a.attacl) x left join pg_roles r on r.oid=x.grantee where c.relnamespace='public'::regnamespace and c.relname = any(pg_temp.nt()) and coalesce(r.rolname,'PUBLIC') not in ('authenticated','service_role')$q$, '0');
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
-- ===== MIGRATION B WITH NATIVE APPLICATIONS SWITCHED ON (simulated), THEN SWITCHED OFF AGAIN =====
SELECT pg_temp.test('B16', $t$  -- publishing a native vacancy once native applications are on: Admin only, no address published
 DECLARE j jsonb; BEGIN
 PERFORM pg_temp.eq('aA', 'select public.careers_native_applications_enabled()::text', 'true');
 PERFORM pg_temp.f('aE', $q$update public.careers_jobs set status='active' where slug='rehearsal-nat'$q$, 'Editors can only manage Draft content');
 PERFORM pg_temp.eq('aO', $q$with u as (update public.careers_jobs set status='active' where slug='rehearsal-nat' returning 1) select count(*) from u$q$, '0');
 PERFORM pg_temp.c(jsonb_array_length(pg_temp.feed('nat')) = 0, 'native vacancy public before an Admin published it');
 PERFORM pg_temp.x('aA', $q$update public.careers_jobs set status='active' where slug='rehearsal-nat'$q$);
 j := pg_temp.feed('nat');
 PERFORM pg_temp.c(jsonb_array_length(j) = 1 AND j->0->>'application_method' = 'native' AND j->0->'application_url' = 'null'::jsonb AND j->0->>'published_at' IS NOT NULL, 'feed '||left(j::text,120));
 PERFORM pg_temp.eq('p', $q$select string_agg(event_type, ',' order by created_at, event_type) from public.careers_job_events where job_id='{jn}' and event_type='published'$q$, 'published');
 PERFORM pg_temp.f('aA', $q$update public.careers_jobs set application_url='https://example.com/apply' where slug='rehearsal-nat'$q$, 'A native vacancy cannot carry an external application URL');
 END;
$t$);
SELECT pg_temp.test('B17', $t$  -- web applications: native, active vacancies only
 DECLARE j text; BEGIN PERFORM pg_temp.cand('c');
 PERFORM pg_temp.app('b17', 'jn');
 PERFORM pg_temp.eq('p', $q$select source||' '||status from public.careers_applications where id='{b17}'$q$, 'web_form new');
 PERFORM pg_temp.c(pg_temp.bj('aA', 'nat-hold', 'native', '') = '', 'native draft'); PERFORM pg_temp.sv('jnh', 'p', $q$select id from public.careers_jobs where slug='rehearsal-nat-hold'$q$);
 PERFORM pg_temp.f('s', $q$insert into public.careers_applications(job_id,candidate_id) values('{jnh}','{c}')$q$, 'not accepting applications');
 PERFORM pg_temp.x('aA', $q$update public.careers_jobs set status='active' where slug='rehearsal-nat-hold'$q$);
 PERFORM pg_temp.x('aA', $q$update public.careers_jobs set status='on_hold' where slug='rehearsal-nat-hold'$q$);
 PERFORM pg_temp.sv('jsw', 'p', $q$select id from public.careers_jobs where slug='rehearsal-sw'$q$);
 FOREACH j IN ARRAY ARRAY['jx','jsw','jnh','jc','jd'] LOOP  -- external active (two), native paused, native closed, native draft
  PERFORM pg_temp.f('s', format($q$insert into public.careers_applications(job_id,candidate_id) values('{%s}','{c}')$q$, j), 'not accepting applications'); END LOOP;
 PERFORM pg_temp.ne('expired native vacancy NOT EXECUTED: same reason as test 06 (an active vacancy with a past expiry arises only as time passes; existing triggers are not switched off)');
 END;
$t$);
SELECT pg_temp.test('B18', $t$  -- switching the method of a published vacancy
 PERFORM pg_temp.cand('c');
 PERFORM pg_temp.f('aA', $q$update public.careers_jobs set application_method='external' where slug='rehearsal-nat'$q$, 'A valid HTTPS application URL is required');
 PERFORM pg_temp.x('aA', $q$update public.careers_jobs set application_method='external', application_url='https://example.com/apply/nat' where slug='rehearsal-nat'$q$);
 PERFORM pg_temp.c(pg_temp.feed('nat')->0->>'application_method' = 'external' AND pg_temp.feed('nat')->0->>'application_url' = 'https://example.com/apply/nat', 'feed after switching to external');
 PERFORM pg_temp.f('s', $q$insert into public.careers_applications(job_id,candidate_id) values('{jn}','{c}')$q$, 'not accepting applications');
 PERFORM pg_temp.eq('aA', $q$select count(*) from public.careers_applications where job_id='{jn}'$q$, '1');   -- the earlier application is kept and readable
 PERFORM pg_temp.f('aA', $q$update public.careers_jobs set application_method='native' where slug='rehearsal-nat'$q$, 'A native vacancy cannot carry an external application URL');
 PERFORM pg_temp.x('aA', $q$update public.careers_jobs set application_method='native', application_url=null where slug='rehearsal-nat'$q$);
 PERFORM pg_temp.c(pg_temp.feed('nat')->0->>'application_method' = 'native' AND pg_temp.feed('nat')->0->'application_url' = 'null'::jsonb, 'feed after switching back to native');
 PERFORM pg_temp.x('s', $q$insert into public.careers_applications(job_id,candidate_id) values('{jn}','{c}')$q$);
 PERFORM pg_temp.eq('p', $q$select string_agg(event_type, ',' order by event_type) from public.careers_job_events where job_id='{jn}'$q$, 'created,paused,published,returned_to_draft,updated,updated');
$t$);
SELECT pg_temp.test('B19', $t$  -- switching native applications off again closes the door without removing anything
 PERFORM pg_temp.cand('c'); PERFORM pg_temp.sw(false);
 PERFORM pg_temp.f('s', $q$insert into public.careers_applications(job_id,candidate_id) values('{jn}','{c}')$q$, 'not accepting applications');
 PERFORM pg_temp.f('s', $q$insert into public.careers_applications(job_id,candidate_id) values('{jo}','{c}')$q$, 'not accepting applications');
 PERFORM pg_temp.c(jsonb_array_length(pg_temp.feed('nat')) = 1, 'published native vacancy disappeared');
 PERFORM pg_temp.f('aA', $q$update public.careers_jobs set summary='Changed while off' where slug='rehearsal-nat'$q$, 'Native applications are not available yet');
 PERFORM pg_temp.x('aA', $q$update public.careers_jobs set status='on_hold' where slug='rehearsal-nat'$q$);
 PERFORM pg_temp.c(jsonb_array_length(pg_temp.feed('nat')) = 0, 'paused native vacancy still public');
 PERFORM pg_temp.f('aA', $q$update public.careers_jobs set status='active' where slug='rehearsal-nat'$q$, 'Native applications are not available yet');
 PERFORM pg_temp.x('aA', $q$update public.careers_jobs set status='closed' where id='{jo}'$q$);
 PERFORM pg_temp.eq('aA', $q$select count(*) from public.careers_applications where job_id='{jn}'$q$, '2');
 PERFORM pg_temp.x('aA', $q$update public.careers_jobs set summary='External vacancies are unaffected' where slug='rehearsal-lg-active'$q$);
 PERFORM pg_temp.c(jsonb_array_length(pg_temp.feed('lg-active')) = 1, 'external vacancy affected by the switch');
$t$);
SELECT pg_temp.test('B20', $t$  -- final state inside the transaction
 PERFORM pg_temp.c(pg_temp.sub('{fp0}') = pg_temp.sub('{fpre}'), 'objects at the start of the transaction differ from the read-only fingerprint taken before the rehearsal: '||pg_temp.sub('{fp0}'));
 PERFORM pg_temp.c(pg_temp.fp() = pg_temp.sub('{fp1}'), 'structure after all tests differs from the structure immediately after the migration: '||pg_temp.fp());
 PERFORM pg_temp.eq('p', $q$select count(*) from public.careers_jobs where slug not like 'rehearsal-%' and application_method <> 'external'$q$, '0');
 PERFORM pg_temp.info('FINGERPRINT AFTER MIGRATION B (compare with the permanent installation): '||pg_temp.fp()||'; pre-rehearsal read-only value '||pg_temp.sub('{fpre}')||'; at start '||pg_temp.sub('{fp0}'));
 PERFORM pg_temp.info('ran as '||current_user||' (session '||session_user||', superuser '||(SELECT rolsuper FROM pg_roles WHERE rolname=current_user)||', bypassrls '||(SELECT rolbypassrls FROM pg_roles WHERE rolname=current_user)||'), PostgreSQL '||current_setting('server_version'));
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
