-- HOSTED ROLLBACK REHEARSAL of Migration G (two-step sign-in enforced for staff). PREPARED, NOT AUTHORIZED.
-- Never commits: there is no COMMIT in this script, the last statement always raises REHEARSAL_RESULT, and a ROLLBACK
-- follows it. No data is read or written except the two lockout checks; no sign-in identity is created or needed.
-- Run it only AFTER the Admin has registered two authenticators: it refuses otherwise, exactly as the migration will.
-- The statements between the two marks are the statements of proposed-applications-migration-g.sql, unchanged.
BEGIN;
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '120s';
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
CREATE TEMP TABLE ids(k text PRIMARY KEY, v text) ON COMMIT DROP;
INSERT INTO ids VALUES ('fp0', pg_temp.fp());
-- >>> Migration G
DO $$ DECLARE missing int; BEGIN
 IF to_regprocedure('public.careers_role()') IS NULL THEN RAISE EXCEPTION 'careers_role() is not installed'; END IF;
 SELECT count(*) INTO missing FROM public.careers_admin_users r
  WHERE r.active AND NOT EXISTS (SELECT 1 FROM auth.mfa_factors f WHERE f.user_id = r.user_id AND f.factor_type = 'totp' AND f.status = 'verified');
 IF missing > 0 THEN RAISE EXCEPTION 'Enforcement refused: % active staff member(s) have no confirmed authenticator', missing; END IF;
 IF NOT EXISTS (SELECT 1 FROM public.careers_admin_users r WHERE r.active AND r.role = 'admin'
   AND (SELECT count(*) FROM auth.mfa_factors f WHERE f.user_id = r.user_id AND f.factor_type = 'totp' AND f.status = 'verified') >= 2) THEN
  RAISE EXCEPTION 'Enforcement refused: no active Admin has two confirmed authenticators (recovery)'; END IF;
END $$;

-- The function belongs to a restricted role; the same temporary membership as the role-check repair of 7 Dec 2026.
GRANT sync_careers_role_reader TO CURRENT_USER WITH INHERIT TRUE, SET FALSE;
CREATE OR REPLACE FUNCTION public.careers_role() RETURNS text LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $function$
 SELECT r.role FROM public.careers_admin_users AS r
 WHERE r.active
   AND r.user_id = coalesce(
         nullif(pg_catalog.current_setting('request.jwt.claim.sub', true), ''),
         (nullif(pg_catalog.current_setting('request.jwt.claims', true), '')::jsonb ->> 'sub')
       )::uuid
   AND coalesce(
         nullif(pg_catalog.current_setting('request.jwt.claim.aal', true), ''),
         (nullif(pg_catalog.current_setting('request.jwt.claims', true), '')::jsonb ->> 'aal')
       ) = 'aal2'
$function$;
REVOKE sync_careers_role_reader FROM CURRENT_USER;
DO $$ BEGIN
 IF EXISTS (SELECT 1 FROM pg_catalog.pg_auth_members WHERE roleid = 'sync_careers_role_reader'::regrole AND (inherit_option OR set_option)) THEN RAISE EXCEPTION 'The temporary membership was not removed'; END IF;
END $$;

DO $$ BEGIN
 PERFORM set_config('request.jwt.claim.sub', '', true); PERFORM set_config('request.jwt.claim.aal', '', true);
 PERFORM set_config('request.jwt.claims', json_build_object('sub', (SELECT user_id FROM public.careers_admin_users WHERE active AND role = 'admin' LIMIT 1), 'role', 'authenticated', 'aal', 'aal1')::text, true);
 IF public.careers_role() IS NOT NULL THEN RAISE EXCEPTION 'A password-only session still has a role'; END IF;
 PERFORM set_config('request.jwt.claims', json_build_object('sub', (SELECT user_id FROM public.careers_admin_users WHERE active AND role = 'admin' LIMIT 1), 'role', 'authenticated')::text, true);
 IF public.careers_role() IS NOT NULL THEN RAISE EXCEPTION 'A session without an assurance level still has a role'; END IF;
 PERFORM set_config('request.jwt.claims', json_build_object('sub', (SELECT user_id FROM public.careers_admin_users WHERE active AND role = 'admin' LIMIT 1), 'role', 'authenticated', 'aal', 'aal2')::text, true);
 IF public.careers_role() IS DISTINCT FROM 'admin' THEN RAISE EXCEPTION 'A two-step Admin session has no role'; END IF;
 PERFORM set_config('request.jwt.claims', '', true);
END $$;
-- <<< Migration G
DO $$ BEGIN
 RAISE EXCEPTION 'REHEARSAL_RESULT passed: lockout checks held; a password-only session has no role; a two-step Admin session is Admin. Fingerprint before: % ; with enforcement: % . Nothing was kept.', (SELECT v FROM ids WHERE k = 'fp0'), pg_temp.fp();
END $$;
ROLLBACK;
