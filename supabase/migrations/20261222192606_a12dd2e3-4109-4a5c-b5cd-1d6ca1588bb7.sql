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
-- ===== PART 2: clean-up (refuses until every fictional application is erased) =====
BEGIN;
SET LOCAL lock_timeout = '5s';
DO $$ BEGIN
 IF EXISTS (SELECT 1 FROM public.careers_applications a JOIN public.careers_jobs j ON j.id = a.job_id WHERE left(j.slug,16) = 'acceptance-test-' AND a.anonymized_at IS NULL) THEN RAISE EXCEPTION 'A fictional application is not anonymized yet: run the erasure step first'; END IF;
 IF EXISTS (SELECT 1 FROM public.careers_application_documents d JOIN public.careers_applications a ON a.id = d.application_id JOIN public.careers_jobs j ON j.id = a.job_id WHERE left(j.slug,16) = 'acceptance-test-' AND d.deleted_at IS NULL) THEN RAISE EXCEPTION 'A fictional document is not deleted yet'; END IF;
 IF public.careers_native_applications_enabled() THEN RAISE EXCEPTION 'Part 1 did not switch native applications off'; END IF;
END $$;
SET LOCAL ROLE service_role;
UPDATE public.careers_jobs SET status = 'archived' WHERE left(slug,16) = 'acceptance-test-' AND status = 'closed';
RESET ROLE;
DELETE FROM public.careers_admin_users r USING auth.users u WHERE u.id = r.user_id AND u.email IN ('atlas-acceptance-admin@example.invalid','atlas-acceptance-editor@example.invalid','atlas-acceptance-outsider@example.invalid');
DO $$ BEGIN
 IF public.careers_native_applications_enabled() THEN RAISE EXCEPTION 'Native applications are still switched on'; END IF;
 IF EXISTS (SELECT 1 FROM public.careers_jobs WHERE left(slug,16) = 'acceptance-test-' AND status NOT IN ('archived','draft')) THEN RAISE EXCEPTION 'An acceptance vacancy is not archived'; END IF;
 IF EXISTS (SELECT 1 FROM public.careers_admin_users r JOIN auth.users u ON u.id = r.user_id WHERE u.email LIKE 'atlas-acceptance-%@example.invalid') THEN RAISE EXCEPTION 'A temporary staff registration remains'; END IF;
END $$;
COMMIT;
SELECT 'acceptance teardown complete' AS result, public.careers_native_applications_enabled() AS native_switch,
 (SELECT string_agg(r.role||':'||r.active||':'||u.email, ', ' ORDER BY u.email) FROM public.careers_admin_users r JOIN auth.users u ON u.id = r.user_id) AS staff,
 (SELECT count(*) FROM public.careers_applications a JOIN public.careers_jobs j ON j.id = a.job_id WHERE left(j.slug,16) = 'acceptance-test-') AS fictional_applications_retained_anonymized;