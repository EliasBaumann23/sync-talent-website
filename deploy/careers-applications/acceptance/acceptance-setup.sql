-- PACKAGE 6, STEP 2 OF THE HOSTED ACCEPTANCE RUN. PREPARED, NOT AUTHORIZED, NOT EXECUTED ON HOSTED.
-- Run once, after "acceptance.ts prepare" created the three temporary sign-in identities, and only with Elias's
-- authorization for the acceptance run. One transaction; it stops without changing anything if a precondition fails.
-- What it does, all of it fictional and reversible by acceptance-teardown.sql except where stated:
--   1. registers the three temporary identities as staff (Admin, Editor; the third stays without a role);
--   2. registers the FICTIONAL test notice "ACCEPTANCE-TEST-1" (EN, ES), dated 1 Jan 2000 so that any real notice takes
--      precedence at once. PERMANENT: notice records cannot be deleted. The application service refuses it for every real vacancy;
--   3. switches native applications ON for the duration of the run (same statement as proposed-native-switch-on.sql);
--   4. creates the fictional vacancy "acceptance-test-run-1" and makes it active. It is never public (Migration E).
BEGIN;
SET LOCAL lock_timeout = '5s';
DO $$ DECLARE n int; BEGIN
 IF to_regprocedure('public.careers_guard_acceptance_job()') IS NULL THEN RAISE EXCEPTION 'Migration E is not installed'; END IF;
 IF to_regprocedure('public.careers_guard_acceptance_window()') IS NULL THEN RAISE EXCEPTION 'Migration F is not installed: the acceptance window would not be closed to real vacancies'; END IF;
 IF public.careers_native_applications_enabled() THEN RAISE EXCEPTION 'Native applications are already switched on'; END IF;
 IF EXISTS (SELECT 1 FROM public.careers_jobs WHERE status = 'active' AND application_method = 'native') THEN RAISE EXCEPTION 'A native vacancy is already active'; END IF;
 IF EXISTS (SELECT 1 FROM public.careers_jobs WHERE slug = 'acceptance-test-run-1') THEN RAISE EXCEPTION 'The acceptance vacancy already exists'; END IF;
 SELECT count(*) INTO n FROM auth.users WHERE email IN ('atlas-acceptance-admin@example.invalid','atlas-acceptance-editor@example.invalid','atlas-acceptance-outsider@example.invalid');
 IF n <> 3 THEN RAISE EXCEPTION 'Expected the 3 temporary identities, found %: run "acceptance.ts prepare" first', n; END IF;
 IF EXISTS (SELECT 1 FROM public.careers_admin_users r JOIN auth.users u ON u.id = r.user_id WHERE u.email LIKE 'atlas-acceptance-%@example.invalid') THEN RAISE EXCEPTION 'A temporary identity is already staff'; END IF;
END $$;

INSERT INTO public.careers_admin_users(user_id, role, active)
 SELECT id, CASE email WHEN 'atlas-acceptance-admin@example.invalid' THEN 'admin' ELSE 'editor' END, true FROM auth.users
 WHERE email IN ('atlas-acceptance-admin@example.invalid','atlas-acceptance-editor@example.invalid');

INSERT INTO public.careers_privacy_notices(version, language, effective_from, content_sha256, public_url)
 SELECT 'ACCEPTANCE-TEST-1', v.language, '2000-01-01T00:00:00Z', v.sha, 'https://sync-talent.io/careers/privacy'
 FROM (VALUES ('en', '341f55ae3a95c5b43397b88e38a7d5fea2ee56f545f987cb5f64cdd9d0877046'), ('es', '9e4aaa6e865e284e35ea72bb09d494dca996a4b3abc8ec5b481130e018e70ea4')) AS v(language, sha)
 WHERE NOT EXISTS (SELECT 1 FROM public.careers_privacy_notices n WHERE n.version = 'ACCEPTANCE-TEST-1' AND n.language = v.language);

CREATE OR REPLACE FUNCTION public.careers_native_applications_enabled() RETURNS boolean LANGUAGE sql STABLE SET search_path = pg_catalog AS $$
 SELECT true
$$;

SET LOCAL ROLE service_role;
INSERT INTO public.careers_jobs(slug,title,function,employment_type,work_model,country,location_display,summary,about_opportunity,mandate,responsibilities,candidate_profile,opportunity_offers,client_visibility,public_company_description,application_method)
 VALUES ('acceptance-test-run-1','FICTIONAL Acceptance Test Position','Quality Assurance','Full-time','Remote','Mexico','Testville (fictional)','Fictional vacancy for the technical acceptance run. Not a real opportunity.',
  'Fictional.','Fictional.','Fictional.','Fictional.','Fictional.','confidential','Fictional test record. Not a company.','native');
UPDATE public.careers_jobs SET status = 'active' WHERE slug = 'acceptance-test-run-1';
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
SELECT 'acceptance setup complete' AS result, (SELECT string_agg(r.role||':'||u.email, ', ' ORDER BY u.email) FROM public.careers_admin_users r JOIN auth.users u ON u.id = r.user_id WHERE r.active) AS active_staff,
 public.careers_native_applications_enabled() AS native_switch, (SELECT count(*) FROM public.careers_public_positions) AS public_vacancies;
