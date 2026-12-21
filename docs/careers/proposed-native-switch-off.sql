-- PROPOSED, NOT EXECUTED. Switches native candidate applications OFF again (the Migration B text, byte for byte).
-- Refuses while a native vacancy is still active: put those on hold or close them first, so that no public page offers
-- a form that the database would refuse. Applications already received are not affected.
BEGIN;
DO $$ BEGIN
 IF EXISTS (SELECT 1 FROM public.careers_jobs WHERE status = 'active' AND application_method = 'native') THEN RAISE EXCEPTION 'A native vacancy is still active'; END IF;
END $$;
CREATE OR REPLACE FUNCTION public.careers_native_applications_enabled() RETURNS boolean LANGUAGE sql STABLE SET search_path = pg_catalog AS $$
 SELECT false
$$;
DO $$ BEGIN IF public.careers_native_applications_enabled() THEN RAISE EXCEPTION 'The switch did not change'; END IF; END $$;
COMMIT;
