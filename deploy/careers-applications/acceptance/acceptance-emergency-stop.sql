-- PACKAGE 6, EMERGENCY STOP OF THE ACCEPTANCE RUN. PREPARED, NOT EXECUTED ON HOSTED.
-- Run this whenever the acceptance run fails, is interrupted, or its state is unclear. It needs nothing from the run:
-- no state file, no temporary password, no finished clean-up. It never refuses and may be run any number of times.
-- CONTAINMENT ONLY. It does not erase, archive or delete anything (that is the clean-up: acceptance-recover.sql,
-- "acceptance.ts cleanup", acceptance-teardown.sql, "acceptance.ts finish").
--   Step 1  native applications are switched OFF (the Migration B text, byte for byte). From this moment the
--           application service refuses every submission, fictional or not, and no native vacancy can be activated.
--   Step 2  every fictional vacancy that is active or on hold is closed.
--   Step 3  the temporary staff registrations are deactivated (kept, so that an authorized clean-up can reactivate
--           the temporary Admin; Elias's own Admin registration is never touched).
-- Each step stands alone: step 1 is first and unconditional, and a failure of step 2 or 3 is reported in the result
-- row instead of undoing step 1. Works whether the tool runs the script as one transaction or statement by statement.
SET lock_timeout = '10s';
CREATE OR REPLACE FUNCTION public.careers_native_applications_enabled() RETURNS boolean LANGUAGE sql STABLE SET search_path = pg_catalog AS $$
 SELECT false
$$;
DO $$ BEGIN
 BEGIN
  SET LOCAL ROLE service_role;
  UPDATE public.careers_jobs SET status = 'closed' WHERE left(slug, 16) = 'acceptance-test-' AND status IN ('active', 'on_hold');
  RESET ROLE;
 EXCEPTION WHEN OTHERS THEN RESET ROLE; RAISE WARNING 'EMERGENCY STOP step 2 (close the fictional vacancies) failed: % %', SQLSTATE, SQLERRM; END;
END $$;
DO $$ BEGIN
 BEGIN
  UPDATE public.careers_admin_users AS r SET active = false FROM auth.users AS u
   WHERE u.id = r.user_id AND r.active AND u.email IN ('atlas-acceptance-admin@example.invalid', 'atlas-acceptance-editor@example.invalid', 'atlas-acceptance-outsider@example.invalid');
 EXCEPTION WHEN OTHERS THEN RAISE WARNING 'EMERGENCY STOP step 3 (deactivate the temporary staff) failed: % %', SQLSTATE, SQLERRM; END;
END $$;
RESET lock_timeout;
-- The result row. CONTAINED means: switch off, no fictional vacancy open, no temporary staff member active.
SELECT CASE WHEN NOT public.careers_native_applications_enabled()
             AND NOT EXISTS (SELECT 1 FROM public.careers_jobs WHERE left(slug, 16) = 'acceptance-test-' AND status IN ('active', 'on_hold'))
             AND NOT EXISTS (SELECT 1 FROM public.careers_admin_users AS r JOIN auth.users AS u ON u.id = r.user_id WHERE r.active AND u.email LIKE 'atlas-acceptance-%@example.invalid')
        THEN 'CONTAINED' ELSE 'NOT CONTAINED: run again, then read the warnings' END AS result,
 public.careers_native_applications_enabled() AS native_switch,
 (SELECT count(*) FROM public.careers_jobs WHERE left(slug, 16) = 'acceptance-test-' AND status IN ('active', 'on_hold')) AS fictional_vacancies_open,
 (SELECT count(*) FROM public.careers_admin_users AS r JOIN auth.users AS u ON u.id = r.user_id WHERE r.active AND u.email LIKE 'atlas-acceptance-%@example.invalid') AS temporary_staff_active,
 (SELECT count(*) FROM public.careers_jobs WHERE status = 'active' AND application_method = 'native' AND left(slug, 16) <> 'acceptance-test-') AS real_native_vacancies_active_must_be_0,
 (SELECT count(*) FROM public.careers_applications AS a JOIN public.careers_jobs AS j ON j.id = a.job_id WHERE left(j.slug, 16) = 'acceptance-test-' AND a.anonymized_at IS NULL) AS fictional_applications_still_to_erase,
 (SELECT count(*) FROM public.careers_applications AS a JOIN public.careers_jobs AS j ON j.id = a.job_id WHERE left(j.slug, 16) <> 'acceptance-test-') AS real_applications;
