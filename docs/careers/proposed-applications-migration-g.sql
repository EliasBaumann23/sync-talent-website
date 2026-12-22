-- MIGRATION G: two-step sign-in enforced for staff. PREPARED, NOT AUTHORIZED, NOT EXECUTED ON HOSTED.
-- One change: careers_role() answers only for a session that passed the second step (assurance level "aal2").
-- Every staff access rule (29 policies) and every staff check in a trigger asks careers_role(), and the staff
-- functions ask it for any session that is not two-step, so this is the single switch. A password-only session,
-- including one opened before this migration, gets no role and therefore no staff access.
-- It refuses to run while an active staff member has no confirmed authenticator (lockout prevention).
-- Rollback: section at the end (the installed definition of 22 Dec 2026, unchanged).
BEGIN;
SET LOCAL lock_timeout = '5s';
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
COMMIT;
SELECT 'two-step sign-in enforced' AS result, pg_get_userbyid(proowner) AS owner, prosecdef AS definer,
 has_function_privilege('authenticated', oid, 'execute') AS signed_in_may_call, has_function_privilege('anon', oid, 'execute') AS anonymous_may_call
 FROM pg_proc WHERE oid = 'public.careers_role()'::regprocedure;

-- ROLLBACK (run only to switch enforcement off again):
-- GRANT sync_careers_role_reader TO CURRENT_USER WITH INHERIT TRUE, SET FALSE;
-- CREATE OR REPLACE FUNCTION public.careers_role() RETURNS text LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $function$
--  SELECT r.role FROM public.careers_admin_users AS r
--  WHERE r.active
--    AND r.user_id = coalesce(
--          nullif(pg_catalog.current_setting('request.jwt.claim.sub', true), ''),
--          (nullif(pg_catalog.current_setting('request.jwt.claims', true), '')::jsonb ->> 'sub')
--        )::uuid
-- $function$;
-- REVOKE sync_careers_role_reader FROM CURRENT_USER;
