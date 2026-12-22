-- PACKAGE 6, TARGETED CONTINUATION, WINDOW OPENING. PREPARED, NOT AUTHORIZED, NOT EXECUTED ON HOSTED.
-- Derived from acceptance-setup.sql (executed on hosted on 22 Dec 2026); differences: ONE temporary identity (Admin), and
-- a new fictional vacancy "acceptance-test-run-2" (run 1 is archived and stays archived). Run once, after
-- "acceptance-targeted.ts prepare", only with Elias's authorization. One transaction; it stops without changing
-- anything if a precondition fails. Reversed by the unchanged acceptance-teardown.sql; stopped at any moment by the
-- unchanged acceptance-emergency-stop.sql. What it does:
--   1. registers the temporary identity as Admin;
--   2. keeps the fictional test notice "ACCEPTANCE-TEST-1" (already recorded on 22 Dec; added only if missing);
--   3. switches native applications ON for the duration of the run;
--   4. creates the fictional vacancy "acceptance-test-run-2" and makes it active. It is never public (Migration E), and
--      no real native vacancy can be activated beside it (Migration F; proven below on a row that is rolled back).
BEGIN;
SET LOCAL lock_timeout = '5s';
DO $$ DECLARE n int; BEGIN
 IF to_regprocedure('public.careers_guard_acceptance_job()') IS NULL THEN RAISE EXCEPTION 'Migration E is not installed'; END IF;
 IF to_regprocedure('public.careers_guard_acceptance_window()') IS NULL THEN RAISE EXCEPTION 'Migration F is not installed: the acceptance window would not be closed to real vacancies'; END IF;
 IF public.careers_native_applications_enabled() THEN RAISE EXCEPTION 'Native applications are already switched on'; END IF;
 IF EXISTS (SELECT 1 FROM public.careers_jobs WHERE status = 'active' AND application_method = 'native') THEN RAISE EXCEPTION 'A native vacancy is already active'; END IF;
 IF EXISTS (SELECT 1 FROM public.careers_jobs WHERE slug = 'acceptance-test-run-2') THEN RAISE EXCEPTION 'The acceptance vacancy already exists'; END IF;
 IF EXISTS (SELECT 1 FROM public.careers_jobs WHERE left(slug,16) = 'acceptance-test-' AND status <> 'archived') THEN RAISE EXCEPTION 'An earlier acceptance vacancy is not archived'; END IF;
 IF EXISTS (SELECT 1 FROM public.careers_applications a JOIN public.careers_jobs j ON j.id = a.job_id WHERE left(j.slug,16) = 'acceptance-test-' AND a.anonymized_at IS NULL) THEN RAISE EXCEPTION 'A fictional application of an earlier run is not erased'; END IF;
 SELECT count(*) INTO n FROM auth.users WHERE email LIKE 'atlas-acceptance-%@example.invalid';
 IF n <> 1 OR NOT EXISTS (SELECT 1 FROM auth.users WHERE email = 'atlas-acceptance-admin@example.invalid') THEN RAISE EXCEPTION 'Expected exactly the temporary Admin identity, found % temporary identities: run "acceptance-targeted.ts prepare" first', n; END IF;
 IF EXISTS (SELECT 1 FROM public.careers_admin_users r JOIN auth.users u ON u.id = r.user_id WHERE u.email LIKE 'atlas-acceptance-%@example.invalid') THEN RAISE EXCEPTION 'A temporary identity is already staff'; END IF;
END $$;

INSERT INTO public.careers_admin_users(user_id, role, active)
 SELECT id, 'admin', true FROM auth.users WHERE email = 'atlas-acceptance-admin@example.invalid';

INSERT INTO public.careers_privacy_notices(version, language, effective_from, content_sha256, public_url)
 SELECT 'ACCEPTANCE-TEST-1', v.language, '2000-01-01T00:00:00Z', v.sha, 'https://sync-talent.io/careers/privacy'
 FROM (VALUES ('en', '341f55ae3a95c5b43397b88e38a7d5fea2ee56f545f987cb5f64cdd9d0877046'), ('es', '9e4aaa6e865e284e35ea72bb09d494dca996a4b3abc8ec5b481130e018e70ea4')) AS v(language, sha)
 WHERE NOT EXISTS (SELECT 1 FROM public.careers_privacy_notices n WHERE n.version = 'ACCEPTANCE-TEST-1' AND n.language = v.language);

CREATE OR REPLACE FUNCTION public.careers_native_applications_enabled() RETURNS boolean LANGUAGE sql STABLE SET search_path = pg_catalog AS $$
 SELECT true
$$;

SET LOCAL ROLE service_role;
INSERT INTO public.careers_jobs(slug,title,function,employment_type,work_model,country,location_display,summary,about_opportunity,mandate,responsibilities,candidate_profile,opportunity_offers,client_visibility,public_company_description,application_method)
 VALUES ('acceptance-test-run-2','FICTIONAL Acceptance Test Position','Quality Assurance','Full-time','Remote','Mexico','Testville (fictional)','Fictional vacancy for the technical acceptance run. Not a real opportunity.',
  'Fictional.','Fictional.','Fictional.','Fictional.','Fictional.','confidential','Fictional test record. Not a company.','native');
UPDATE public.careers_jobs SET status = 'active' WHERE slug = 'acceptance-test-run-2';
RESET ROLE;

DO $$ BEGIN
 IF (SELECT status FROM public.careers_jobs WHERE slug = 'acceptance-test-run-2') <> 'active' THEN RAISE EXCEPTION 'The acceptance vacancy is not active'; END IF;
 IF EXISTS (SELECT 1 FROM public.careers_public_positions WHERE left(slug,16) = 'acceptance-test-') THEN RAISE EXCEPTION 'The acceptance vacancy is public'; END IF;
 IF jsonb_array_length(public.careers_public_jobs('acceptance-test-run-2', 0, 10)) <> 0 THEN RAISE EXCEPTION 'The acceptance vacancy is returned by the public feed'; END IF;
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
SELECT 'targeted acceptance window open' AS result, (SELECT string_agg(r.role||':'||u.email, ', ' ORDER BY u.email) FROM public.careers_admin_users r JOIN auth.users u ON u.id = r.user_id WHERE r.active) AS active_staff,
 public.careers_native_applications_enabled() AS native_switch, (SELECT count(*) FROM public.careers_public_positions) AS public_vacancies;
