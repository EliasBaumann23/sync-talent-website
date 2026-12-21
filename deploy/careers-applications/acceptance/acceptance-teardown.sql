-- PACKAGE 6, LAST DATABASE STEP OF THE HOSTED ACCEPTANCE RUN. PREPARED, NOT AUTHORIZED, NOT EXECUTED ON HOSTED.
-- Run after "acceptance.ts run" finished (it erases every fictional application through the real erasure path first).
-- One transaction; refuses while a fictional application still holds personal fields or a file record.
--   1. the fictional vacancy is closed and archived (it stays, with its history; it was never public);
--   2. the temporary staff registrations are removed (the sign-in identities are deleted afterwards by "acceptance.ts finish");
--   3. native applications are switched OFF again with the Migration B text, byte for byte.
-- What remains permanently: the archived fictional vacancy, the anonymized fictional applications and their history,
-- the erasure ledger entries, the consent records, and the fictional notice records (dated 1 Jan 2000).
BEGIN;
SET LOCAL lock_timeout = '5s';
DO $$ BEGIN
 IF EXISTS (SELECT 1 FROM public.careers_applications a JOIN public.careers_jobs j ON j.id = a.job_id WHERE left(j.slug,16) = 'acceptance-test-' AND a.anonymized_at IS NULL) THEN RAISE EXCEPTION 'A fictional application is not anonymized yet: run the erasure step first'; END IF;
 IF EXISTS (SELECT 1 FROM public.careers_application_documents d JOIN public.careers_applications a ON a.id = d.application_id JOIN public.careers_jobs j ON j.id = a.job_id WHERE left(j.slug,16) = 'acceptance-test-' AND d.deleted_at IS NULL) THEN RAISE EXCEPTION 'A fictional document is not deleted yet'; END IF;
 IF EXISTS (SELECT 1 FROM public.careers_jobs WHERE status = 'active' AND application_method = 'native' AND left(slug,16) <> 'acceptance-test-') THEN RAISE EXCEPTION 'A real native vacancy is active: the switch must not be turned off by this script'; END IF;
END $$;
SET LOCAL ROLE service_role;
UPDATE public.careers_jobs SET status = 'closed' WHERE left(slug,16) = 'acceptance-test-' AND status IN ('active','on_hold');
UPDATE public.careers_jobs SET status = 'archived' WHERE left(slug,16) = 'acceptance-test-' AND status = 'closed';
RESET ROLE;
DELETE FROM public.careers_admin_users r USING auth.users u WHERE u.id = r.user_id AND u.email IN ('atlas-acceptance-admin@example.invalid','atlas-acceptance-editor@example.invalid','atlas-acceptance-outsider@example.invalid');
CREATE OR REPLACE FUNCTION public.careers_native_applications_enabled() RETURNS boolean LANGUAGE sql STABLE SET search_path = pg_catalog AS $$
 SELECT false
$$;
DO $$ BEGIN
 IF public.careers_native_applications_enabled() THEN RAISE EXCEPTION 'The switch did not change'; END IF;
 IF EXISTS (SELECT 1 FROM public.careers_jobs WHERE left(slug,16) = 'acceptance-test-' AND status NOT IN ('archived','draft')) THEN RAISE EXCEPTION 'An acceptance vacancy is not archived'; END IF;
 IF EXISTS (SELECT 1 FROM public.careers_admin_users r JOIN auth.users u ON u.id = r.user_id WHERE u.email LIKE 'atlas-acceptance-%@example.invalid') THEN RAISE EXCEPTION 'A temporary staff registration remains'; END IF;
END $$;
COMMIT;
SELECT 'acceptance teardown complete' AS result, public.careers_native_applications_enabled() AS native_switch,
 (SELECT string_agg(r.role||':'||r.active||':'||u.email, ', ' ORDER BY u.email) FROM public.careers_admin_users r JOIN auth.users u ON u.id = r.user_id) AS staff,
 (SELECT count(*) FROM public.careers_applications a JOIN public.careers_jobs j ON j.id = a.job_id WHERE left(j.slug,16) = 'acceptance-test-') AS fictional_applications_retained_anonymized;
