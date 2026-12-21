-- READ-ONLY. Run after the hosted rollback rehearsal of Migration E (every "expected" below is the rolled-back state),
-- and again after a permanent execution (then the values marked [E] apply instead). Changes nothing.
SELECT
 (SELECT to_regprocedure('public.careers_guard_acceptance_job()') IS NOT NULL) AS migration_e_installed,                 -- expected false  [E: true]
 (SELECT md5(replace(prosrc, chr(13), '')) FROM pg_proc WHERE oid = 'public.careers_sync_public_and_audit()'::regprocedure) AS publication_function,
   -- expected 63396dc152136801ceee69761a599862  [E: 159b53259b0827d60d5270f6bd4a8f7d]
 (SELECT md5(replace(prosrc, chr(13), '')) FROM pg_proc WHERE pronamespace='public'::regnamespace AND proname = 'careers_guard_acceptance_job') AS guard_function,   -- expected (empty)  [E: 948c194e4a522e3dabad727238982340]
 (SELECT pg_get_userbyid(proowner)||':'||prosecdef||':'||proconfig::text FROM pg_proc WHERE oid = 'public.careers_sync_public_and_audit()'::regprocedure) AS publication_function_settings,   -- expected sync_careers_audit_writer:true:{search_path=pg_catalog} (before and after)
 (SELECT string_agg(tgname||':'||tgenabled::text, ',' ORDER BY tgname) FROM pg_trigger WHERE tgrelid='public.careers_jobs'::regclass AND NOT tgisinternal) AS vacancy_triggers,
   -- expected careers_sync_public_and_audit:O,careers_validate_job:O  [E: careers_guard_acceptance_job:O,careers_sync_public_and_audit:O,careers_validate_job:O]
 (SELECT count(*) FROM pg_constraint WHERE conname = 'careers_public_positions_no_acceptance') AS public_list_constraint,   -- expected 0  [E: 1]
 (SELECT count(*) FROM pg_auth_members m WHERE m.roleid = 'sync_careers_audit_writer'::regrole AND (m.inherit_option OR m.set_option)) AS temporary_memberships,   -- expected 0 (before and after)
 (SELECT count(*) FROM pg_proc WHERE pronamespace='public'::regnamespace AND proname LIKE 'careers\_%') AS careers_functions,   -- expected 25  [E: 26]
 (SELECT btrim(prosrc) FROM pg_proc WHERE pronamespace='public'::regnamespace AND proname='careers_native_applications_enabled') AS native_switch,   -- expected SELECT false (before and after)
 (SELECT count(*) FROM public.careers_jobs WHERE slug LIKE 'rehearsal-%' OR left(slug,16) = 'acceptance-test-') AS test_vacancies,   -- expected 0
 (SELECT count(*) FROM public.careers_public_positions WHERE left(slug,16) = 'acceptance-test-') AS public_test_vacancies,   -- expected 0, always
 (SELECT concat_ws(',', (SELECT count(*) FROM public.careers_jobs), (SELECT count(*) FROM public.careers_job_events), (SELECT count(*) FROM public.careers_public_positions), (SELECT count(*) FROM public.careers_clients),
   (SELECT count(*) FROM public.careers_admin_users), (SELECT count(*) FROM public.careers_candidates), (SELECT count(*) FROM public.careers_applications), (SELECT count(*) FROM public.careers_application_events),
   (SELECT count(*) FROM public.careers_application_documents), (SELECT count(*) FROM public.careers_consents), (SELECT count(*) FROM public.careers_privacy_notices), (SELECT count(*) FROM public.careers_upload_intents),
   (SELECT count(*) FROM public.careers_download_grants), (SELECT count(*) FROM public.careers_erasure_log), (SELECT count(*) FROM public.careers_apply_limits))) AS record_counts,   -- expected 1,2,0,1,1,0,0,0,0,0,0,0,0,0,0
 (SELECT md5(coalesce(string_agg(to_jsonb(j)::text, '|' ORDER BY j.id), '')) FROM (SELECT id, reference, slug, title, status, application_url, published_at, expires_at, created_at, updated_at, updated_by FROM public.careers_jobs) j) AS vacancy_records,   -- expected d298c7094a4ea8024297754a52a64c36
 (SELECT md5(coalesce(string_agg(to_jsonb(e)::text, '|' ORDER BY e.id), '')) FROM public.careers_job_events e) AS vacancy_history,   -- expected 2fb155eecc78782d408be6fb1b2db11b
 (SELECT count(*) FROM auth.users) AS auth_accounts,                                                                   -- expected 1
 (SELECT count(*) FROM pg_prepared_xacts) AS prepared_transactions,                                                    -- expected 0
 (SELECT string_agg(id||':'||public, ',' ORDER BY id) FROM storage.buckets) AS storage_buckets,                        -- expected careers-cv:false,careers-cv-quarantine:false
 (SELECT count(*) FROM storage.objects) AS stored_files;                                                               -- expected 0
-- The complete fingerprint: docs/careers/migration-b-fingerprint.sql. Expected 242648e52e02b89fd707110a4f488023 (609 lines)
-- [E: the hosted rehearsal's own "AFTER MIGRATION E" value, 612 lines].
