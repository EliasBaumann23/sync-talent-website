-- READ-ONLY. Run after the hosted rollback rehearsal of Migration F (every "expected" below is the rolled-back state),
-- and again after a permanent execution (then the values marked [F] apply instead). Changes nothing.
SELECT
 (SELECT to_regprocedure('public.careers_export_snapshot()') IS NOT NULL) AS migration_f_installed,                    -- expected false  [F: true]
 (SELECT string_agg(proname||'='||md5(replace(prosrc, chr(13), '')), ',' ORDER BY proname) FROM pg_proc WHERE pronamespace='public'::regnamespace AND proname IN ('careers_export_snapshot','careers_guard_acceptance_window')) AS function_texts,
   -- expected (empty)  [F: careers_export_snapshot=7a2db6e2c1f9bb1904253218010dc774,careers_guard_acceptance_window=28c92687368412f8fda692ac850734c2]
 (SELECT string_agg(proname||':'||prosecdef||':'||provolatile::text||':'||coalesce(proacl::text,''), ' ; ' ORDER BY proname) FROM pg_proc WHERE pronamespace='public'::regnamespace AND proname IN ('careers_export_snapshot','careers_guard_acceptance_window')) AS function_permissions,
   -- [F: careers_export_snapshot:false:s:{postgres=X/postgres,service_role=X/postgres} ; careers_guard_acceptance_window:false:v:{postgres=X/postgres,service_role=X/postgres}]
 (SELECT string_agg(tgname||':'||tgenabled::text, ',' ORDER BY tgname) FROM pg_trigger WHERE tgrelid='public.careers_jobs'::regclass AND NOT tgisinternal) AS vacancy_triggers,
   -- expected careers_guard_acceptance_job:O,careers_sync_public_and_audit:O,careers_validate_job:O  [F: careers_guard_acceptance_job:O,careers_guard_acceptance_window:O,careers_sync_public_and_audit:O,careers_validate_job:O]
 (SELECT count(*) FROM pg_proc WHERE pronamespace='public'::regnamespace AND proname LIKE 'careers\_%') AS careers_functions,   -- expected 26  [F: 28]
 (SELECT count(*) FROM information_schema.role_table_grants WHERE grantee IN ('anon','authenticated','service_role') AND table_schema='public' AND table_name LIKE 'careers\_%') AS table_grants,   -- the same number before and after: Migration F grants nothing on any table
 (SELECT btrim(prosrc) FROM pg_proc WHERE pronamespace='public'::regnamespace AND proname='careers_native_applications_enabled') AS native_switch,   -- expected SELECT false (before and after)
 (SELECT count(*) FROM public.careers_jobs WHERE slug LIKE 'rehearsal-%' OR left(slug,16) = 'acceptance-test-') AS test_vacancies,   -- expected 0
 (SELECT concat_ws(',', (SELECT count(*) FROM public.careers_jobs), (SELECT count(*) FROM public.careers_job_events), (SELECT count(*) FROM public.careers_public_positions), (SELECT count(*) FROM public.careers_clients),
   (SELECT count(*) FROM public.careers_admin_users), (SELECT count(*) FROM public.careers_candidates), (SELECT count(*) FROM public.careers_applications), (SELECT count(*) FROM public.careers_application_events),
   (SELECT count(*) FROM public.careers_application_documents), (SELECT count(*) FROM public.careers_consents), (SELECT count(*) FROM public.careers_privacy_notices), (SELECT count(*) FROM public.careers_upload_intents),
   (SELECT count(*) FROM public.careers_download_grants), (SELECT count(*) FROM public.careers_erasure_log), (SELECT count(*) FROM public.careers_apply_limits))) AS record_counts,   -- expected 1,2,0,1,1,0,0,0,0,0,0,0,0,0,0
 (SELECT md5(coalesce(string_agg(to_jsonb(j)::text, '|' ORDER BY j.id), '')) FROM (SELECT id, reference, slug, title, status, application_url, published_at, expires_at, created_at, updated_at, updated_by FROM public.careers_jobs) j) AS vacancy_records,   -- expected d298c7094a4ea8024297754a52a64c36
 (SELECT md5(coalesce(string_agg(to_jsonb(e)::text, '|' ORDER BY e.id), '')) FROM public.careers_job_events e) AS vacancy_history,   -- expected 2fb155eecc78782d408be6fb1b2db11b
 (SELECT count(*) FROM auth.users) AS auth_accounts,                                                                   -- expected 1
 (SELECT count(*) FROM storage.objects) AS stored_files;                                                               -- expected 0
-- The complete fingerprint: docs/careers/migration-b-fingerprint.sql. Before: the "AFTER MIGRATION E" value of the hosted
-- Migration E rehearsal. [F: the hosted Migration F rehearsal's own "AFTER MIGRATION F" value, three lines more.]
