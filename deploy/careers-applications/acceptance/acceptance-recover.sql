-- PACKAGE 6, AUTHORIZED CLEAN-UP AFTER AN EMERGENCY STOP. PREPARED, NOT EXECUTED ON HOSTED.
-- Reactivates ONLY the temporary Admin, so that "acceptance.ts cleanup" can erase the fictional applications through
-- the real erasure path with a staff session. Refuses unless the run is contained: native applications off and no
-- fictional vacancy open. While that holds the temporary Admin can erase and download, but nobody can submit anything.
-- (Alternative without this script: Elias erases the labelled fictional applications from the recruiter screen.)
BEGIN;
SET LOCAL lock_timeout = '5s';
DO $$ BEGIN
 IF public.careers_native_applications_enabled() THEN RAISE EXCEPTION 'Not contained: native applications are switched on. Run acceptance-emergency-stop.sql first'; END IF;
 IF EXISTS (SELECT 1 FROM public.careers_jobs WHERE left(slug, 16) = 'acceptance-test-' AND status IN ('active', 'on_hold')) THEN RAISE EXCEPTION 'Not contained: a fictional vacancy is open. Run acceptance-emergency-stop.sql first'; END IF;
 IF (SELECT count(*) FROM public.careers_admin_users AS r JOIN auth.users AS u ON u.id = r.user_id WHERE u.email = 'atlas-acceptance-admin@example.invalid' AND r.role = 'admin') <> 1 THEN RAISE EXCEPTION 'The temporary Admin registration does not exist'; END IF;
END $$;
UPDATE public.careers_admin_users AS r SET active = true FROM auth.users AS u WHERE u.id = r.user_id AND u.email = 'atlas-acceptance-admin@example.invalid' AND r.role = 'admin';
COMMIT;
SELECT 'temporary Admin reactivated for the clean-up' AS result, public.careers_native_applications_enabled() AS native_switch,
 (SELECT string_agg(r.role||':'||r.active||':'||u.email, ', ' ORDER BY u.email) FROM public.careers_admin_users AS r JOIN auth.users AS u ON u.id = r.user_id) AS staff;
