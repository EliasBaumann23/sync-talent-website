-- PROPOSED, NOT EXECUTED. Switches native candidate applications ON. Needs Elias's explicit authorization each time.
-- One statement in one transaction. Owner, permissions and settings of the function are kept (CREATE OR REPLACE).
-- Effect: a native vacancy may be made active by an Admin, and careers-apply accepts applications for active native
-- vacancies, provided a Privacy Notice is in force and the verification key is configured. External vacancies are unaffected.
-- Reverse with proposed-native-switch-off.sql, which restores the Migration B text exactly (the fingerprint returns to its value).
BEGIN;
DO $$ BEGIN
 IF public.careers_native_applications_enabled() THEN RAISE EXCEPTION 'Native applications are already switched on'; END IF;
 IF NOT EXISTS (SELECT 1 FROM public.careers_privacy_notices WHERE effective_from <= clock_timestamp()) THEN RAISE EXCEPTION 'No Privacy Notice is in force: native applications stay off'; END IF;
END $$;
CREATE OR REPLACE FUNCTION public.careers_native_applications_enabled() RETURNS boolean LANGUAGE sql STABLE SET search_path = pg_catalog AS $$
 SELECT true
$$;
DO $$ DECLARE f oid := 'public.careers_native_applications_enabled()'::regprocedure; BEGIN
 IF NOT public.careers_native_applications_enabled() THEN RAISE EXCEPTION 'The switch did not change'; END IF;
 IF has_function_privilege('anon', f, 'EXECUTE') OR NOT has_function_privilege('service_role', f, 'EXECUTE') OR (SELECT prosecdef FROM pg_proc WHERE oid = f) THEN RAISE EXCEPTION 'Permissions of the switch changed'; END IF;
END $$;
COMMIT;
