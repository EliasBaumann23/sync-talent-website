-- PACKAGE 6, REOPENING THE ACCEPTANCE WINDOW AFTER A CONTAINED RUN. PREPARED, NOT AUTHORIZED, NOT EXECUTED ON HOSTED.
-- For one case only: a run was stopped (acceptance-emergency-stop.sql, result CONTAINED) before any fictional
-- application existed, and the SAME run is continued, e.g. with the applications submitted by hand because the bot
-- check refuses an automated browser. It creates nothing: no identity, no notice, no vacancy. One transaction; it stops
-- without changing anything if a precondition fails. Reversed by acceptance-emergency-stop.sql / acceptance-teardown.sql.
--   1. reactivates the temporary Admin and Editor registrations of acceptance-setup.sql;
--   2. switches native applications ON for the duration of the run (same statement as acceptance-setup.sql);
--   3. makes the existing fictional vacancy "acceptance-test-run-1" active again. It is never public (Migration E).
-- The closing checks are those of acceptance-setup.sql, word for word.
BEGIN;
SET LOCAL lock_timeout = '5s';
DO $$ DECLARE n int; BEGIN
 IF to_regprocedure('public.careers_guard_acceptance_job()') IS NULL THEN RAISE EXCEPTION 'Migration E is not installed'; END IF;
 IF to_regprocedure('public.careers_guard_acceptance_window()') IS NULL THEN RAISE EXCEPTION 'Migration F is not installed: the acceptance window would not be closed to real vacancies'; END IF;
 IF public.careers_native_applications_enabled() THEN RAISE EXCEPTION 'Native applications are already switched on'; END IF;
 IF EXISTS (SELECT 1 FROM public.careers_jobs WHERE status = 'active' AND application_method = 'native') THEN RAISE EXCEPTION 'A native vacancy is already active'; END IF;
 IF (SELECT count(*) FROM public.careers_jobs WHERE left(slug, 16) = 'acceptance-test-') <> 1 OR (SELECT status FROM public.careers_jobs WHERE slug = 'acceptance-test-run-1') IS DISTINCT FROM 'closed' THEN RAISE EXCEPTION 'Expected exactly the closed fictional vacancy acceptance-test-run-1'; END IF;
 IF EXISTS (SELECT 1 FROM public.careers_applications a JOIN public.careers_jobs j ON j.id = a.job_id WHERE left(j.slug, 16) = 'acceptance-test-') THEN RAISE EXCEPTION 'Fictional applications exist: this is not a run stopped before the first application (use acceptance-recover.sql and the clean-up)'; END IF;
 SELECT count(*) INTO n FROM auth.users WHERE email IN ('atlas-acceptance-admin@example.invalid','atlas-acceptance-editor@example.invalid','atlas-acceptance-outsider@example.invalid');
 IF n <> 3 THEN RAISE EXCEPTION 'Expected the 3 temporary identities, found %', n; END IF;
 IF (SELECT string_agg(r.role||':'||r.active, ',' ORDER BY u.email) FROM public.careers_admin_users r JOIN auth.users u ON u.id = r.user_id WHERE u.email LIKE 'atlas-acceptance-%@example.invalid') IS DISTINCT FROM 'admin:false,editor:false' THEN RAISE EXCEPTION 'Expected the deactivated temporary Admin and Editor registrations and no other'; END IF;
END $$;

UPDATE public.careers_admin_users AS r SET active = true FROM auth.users AS u
 WHERE u.id = r.user_id AND u.email IN ('atlas-acceptance-admin@example.invalid','atlas-acceptance-editor@example.invalid');

CREATE OR REPLACE FUNCTION public.careers_native_applications_enabled() RETURNS boolean LANGUAGE sql STABLE SET search_path = pg_catalog AS $$
 SELECT true
$$;

SET LOCAL ROLE service_role;
UPDATE public.careers_jobs SET status = 'active' WHERE slug = 'acceptance-test-run-1' AND status = 'closed';
RESET ROLE;

DO $$ BEGIN
 IF (SELECT status FROM public.careers_jobs WHERE slug = 'acceptance-test-run-1') <> 'active' THEN RAISE EXCEPTION 'The acceptance vacancy is not active'; END IF;
 IF EXISTS (SELECT 1 FROM public.careers_public_positions WHERE left(slug,16) = 'acceptance-test-') THEN RAISE EXCEPTION 'The acceptance vacancy is public'; END IF;
 IF jsonb_array_length(public.careers_public_jobs('acceptance-test-run-1', 0, 10)) <> 0 THEN RAISE EXCEPTION 'The acceptance vacancy is returned by the public feed'; END IF;
 IF (SELECT count(*) FROM public.careers_jobs WHERE status = 'active' AND application_method = 'native') <> 1 THEN RAISE EXCEPTION 'Unexpected active native vacancies'; END IF;
 -- The window is closed to real vacancies: proven here on a row that this transaction creates and removes again.
 BEGIN
  SET LOCAL ROLE service_role;
  INSERT INTO public.careers_jobs(slug,title,function,employment_type,work_model,country,location_display,summary,about_opportunity,mandate,responsibilities,candidate_profile,opportunity_offers,client_visibility,public_company_description,application_method)
   VALUES ('window-probe-not-a-vacancy','Probe','Quality Assurance','Full-time','Remote','Mexico','Probe','p','p','p','p','p','p','confidential','p','native');
  UPDATE public.careers_jobs SET status = 'active' WHERE slug = 'window-probe-not-a-vacancy';
  RAISE EXCEPTION 'WINDOW_OPEN';
 EXCEPTION WHEN OTHERS THEN
  RESET ROLE;
  IF SQLERRM NOT LIKE '%while an acceptance-test vacancy is active%' THEN RAISE EXCEPTION 'A real native vacancy could be activated during the acceptance window (%)', SQLERRM; END IF;
 END;
 IF EXISTS (SELECT 1 FROM public.careers_jobs WHERE slug = 'window-probe-not-a-vacancy') THEN RAISE EXCEPTION 'The probe row was not rolled back'; END IF;
END $$;
COMMIT;
SELECT 'acceptance window reopened' AS result, (SELECT string_agg(r.role||':'||u.email, ', ' ORDER BY u.email) FROM public.careers_admin_users r JOIN auth.users u ON u.id = r.user_id WHERE r.active) AS active_staff,
 public.careers_native_applications_enabled() AS native_switch, (SELECT count(*) FROM public.careers_public_positions) AS public_vacancies;
