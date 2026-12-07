-- Careers role-check repair (proposed, NOT applied)
-- Replaces only the body of public.careers_role(). Owner, SECURITY DEFINER,
-- search_path, signature and grants are preserved by CREATE OR REPLACE.
CREATE OR REPLACE FUNCTION public.careers_role()
 RETURNS text
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
 SELECT r.role FROM public.careers_admin_users AS r
 WHERE r.active
   AND r.user_id = nullif(coalesce(
         pg_catalog.current_setting('request.jwt.claim.sub', true),
         (pg_catalog.nullif(pg_catalog.current_setting('request.jwt.claims', true), '')::jsonb ->> 'sub')
       ), '')::uuid
$function$;
