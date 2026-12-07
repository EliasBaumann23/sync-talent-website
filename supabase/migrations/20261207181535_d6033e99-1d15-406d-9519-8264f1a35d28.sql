GRANT sync_careers_role_reader TO CURRENT_USER WITH INHERIT TRUE, SET FALSE;

CREATE OR REPLACE FUNCTION public.careers_role()
 RETURNS text
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
 SELECT r.role FROM public.careers_admin_users AS r
 WHERE r.active
   AND r.user_id = coalesce(
         nullif(pg_catalog.current_setting('request.jwt.claim.sub', true), ''),
         (nullif(pg_catalog.current_setting('request.jwt.claims', true), '')::jsonb ->> 'sub')
       )::uuid
$function$;

REVOKE sync_careers_role_reader FROM CURRENT_USER;

ALTER POLICY careers_own_role ON public.careers_admin_users
  USING (user_id = coalesce(
    nullif(pg_catalog.current_setting('request.jwt.claim.sub', true), ''),
    (nullif(pg_catalog.current_setting('request.jwt.claims', true), '')::jsonb ->> 'sub'))::uuid);

DO $$ BEGIN
  IF pg_catalog.pg_get_userbyid((SELECT proowner FROM pg_catalog.pg_proc WHERE oid='public.careers_role()'::regprocedure)) <> 'sync_careers_role_reader' THEN
    RAISE EXCEPTION 'careers_role owner changed';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_catalog.pg_auth_members WHERE roleid='sync_careers_role_reader'::regrole AND (inherit_option OR set_option)) THEN
    RAISE EXCEPTION 'temporary membership not revoked';
  END IF;
END $$;