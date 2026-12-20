-- READ-ONLY. Run after the hosted rollback rehearsal of Migration D (every "expected" below is the rolled-back state),
-- and again after a permanent execution (then the values marked [D] apply instead). Changes nothing.
SELECT
 (SELECT md5(string_agg(x, E'\n' ORDER BY x COLLATE "C"))||' ('||count(*)||' lines)' FROM (
   WITH t AS (SELECT c.oid, c.relname FROM pg_class c WHERE c.relnamespace='public'::regnamespace AND c.relkind='r' AND c.relname LIKE 'careers\_%')
   SELECT 'f public.'||p.proname||'('||pg_get_function_identity_arguments(p.oid)||') returns '||pg_get_function_result(p.oid)||' owner='||pg_get_userbyid(p.proowner)||' acl='||coalesce(p.proacl::text,'')||' definer='||p.prosecdef||' volatility='||p.provolatile::text||' config='||coalesce(p.proconfig::text,'')||' src='||md5(replace(p.prosrc, chr(13), '')) AS x
    FROM pg_proc p WHERE p.pronamespace='public'::regnamespace AND p.proname LIKE 'careers\_%'
   UNION ALL SELECT 't '||c.relname||' owner='||pg_get_userbyid(c.relowner)||' acl='||coalesce(c.relacl::text,'')||' rls='||c.relrowsecurity||' forced='||c.relforcerowsecurity FROM pg_class c WHERE c.oid IN (SELECT oid FROM t)
   UNION ALL SELECT 'c '||t.relname||' '||a.attname||' '||format_type(a.atttypid,a.atttypmod)||' notnull='||a.attnotnull||' acl='||coalesce(a.attacl::text,'')||' default='||coalesce(pg_get_expr(d.adbin,d.adrelid),'')
    FROM pg_attribute a JOIN t ON t.oid=a.attrelid LEFT JOIN pg_attrdef d ON d.adrelid=a.attrelid AND d.adnum=a.attnum WHERE a.attnum>0 AND NOT a.attisdropped
   UNION ALL SELECT 'p '||t.relname||' '||p.polname||' '||p.polcmd::text||' '||p.polpermissive||' '||p.polroles::regrole[]::text||' using='||coalesce(pg_get_expr(p.polqual,p.polrelid),'')||' check='||coalesce(pg_get_expr(p.polwithcheck,p.polrelid),'') FROM pg_policy p JOIN t ON t.oid=p.polrelid
   UNION ALL SELECT 'g '||t.relname||' '||g.tgname||' '||g.tgenabled::text||' '||pg_get_triggerdef(g.oid) FROM pg_trigger g JOIN t ON t.oid=g.tgrelid WHERE NOT g.tgisinternal
   UNION ALL SELECT 'k '||t.relname||' '||k.conname||' '||k.convalidated||' '||pg_get_constraintdef(k.oid) FROM pg_constraint k JOIN t ON t.oid=k.conrelid
   UNION ALL SELECT 'i '||t.relname||' '||i.indisvalid||' '||pg_get_indexdef(i.indexrelid) FROM pg_index i JOIN t ON t.oid=i.indrelid
   UNION ALL SELECT 'r '||r.rolname||' login='||r.rolcanlogin||' super='||r.rolsuper||' bypassrls='||r.rolbypassrls||' createrole='||r.rolcreaterole||' createdb='||r.rolcreatedb||' inherit='||r.rolinherit FROM pg_roles r WHERE r.rolname LIKE 'sync\_careers\_%' OR r.rolname IN ('anon','authenticated','service_role','authenticator','postgres')
   UNION ALL SELECT 'm '||m.roleid::regrole||' member='||m.member::regrole||' admin='||m.admin_option||' inherit='||m.inherit_option||' set='||m.set_option FROM pg_auth_members m
    WHERE m.roleid::regrole::text LIKE 'sync\_careers\_%' OR m.member::regrole::text LIKE 'sync\_careers\_%' OR m.roleid::regrole::text IN ('anon','authenticated','service_role')
   UNION ALL SELECT 'd '||d.defaclrole::regrole||' '||d.defaclnamespace::regnamespace||' '||d.defaclobjtype::text||' '||d.defaclacl::text FROM pg_default_acl d
   UNION ALL SELECT 'n public acl='||coalesce(n.nspacl::text,'') FROM pg_namespace n WHERE n.nspname='public'
 ) q) AS fingerprint,                                    -- expected 77f8f9a1eee863f6b874319b590755c4 (609 lines)  [D: the hosted rehearsal's "AFTER MIGRATION D" value, also 609 lines]
 current_setting('search_path') AS search_path,          -- expected "$user", public
 (SELECT string_agg(proname||'='||md5(replace(prosrc, chr(13), '')), ', ' ORDER BY proname) FROM pg_proc WHERE pronamespace='public'::regnamespace
   AND proname IN ('careers_guard_document','careers_record_document_checks')) AS replaced_functions,
   -- expected careers_guard_document=cf5ba963e8ca3d1d31095f9fa001efab, careers_record_document_checks=0383e21aaa8b1f8b34129e272d6285e1
   -- [Migration D revision 1: careers_guard_document=8a6b7c702bb45cadf3f6459b8491aa25, careers_record_document_checks=9450f8c705ab8d94237158c354c61f73]
 (SELECT string_agg(proname||':'||pg_get_userbyid(proowner)||':'||prosecdef||':'||coalesce(proconfig::text,'')||':'||coalesce(proacl::text,''), ' ; ' ORDER BY proname) FROM pg_proc WHERE pronamespace='public'::regnamespace
   AND proname IN ('careers_guard_document','careers_record_document_checks')) AS function_settings,
   -- expected (before and after) careers_guard_document:postgres:false:{search_path=pg_catalog}:{postgres=X/postgres,service_role=X/postgres} ; careers_record_document_checks:postgres:false:{search_path=pg_catalog}:{postgres=X/postgres,service_role=X/postgres}
 (SELECT bool_or(position('Migration D' IN prosrc) > 0) FROM pg_proc WHERE pronamespace='public'::regnamespace AND proname IN ('careers_guard_document','careers_record_document_checks')) AS migration_d_installed,   -- expected false  [D: true]
 (SELECT count(*) FROM pg_proc WHERE pronamespace='public'::regnamespace AND proname LIKE 'careers\_%') AS careers_functions,                            -- expected 25 (before and after)
 (SELECT string_agg(tgname||':'||tgenabled::text, ',' ORDER BY tgname) FROM pg_trigger WHERE tgrelid='public.careers_application_documents'::regclass AND NOT tgisinternal) AS document_triggers,   -- expected careers_audit_document:O,careers_guard_document:O
 (SELECT relacl::text FROM pg_class WHERE oid='public.careers_application_documents'::regclass) AS document_table_permissions,                           -- expected {postgres=arwdDxtm/postgres,service_role=arw/postgres}
 (SELECT btrim(prosrc) FROM pg_proc WHERE pronamespace='public'::regnamespace AND proname='careers_native_applications_enabled') AS native_switch,       -- expected SELECT false (before and after)
 (SELECT count(*) FROM public.careers_jobs WHERE slug LIKE 'rehearsal-%') AS rehearsal_vacancies,                      -- expected 0
 (SELECT concat_ws(',', (SELECT count(*) FROM public.careers_jobs), (SELECT count(*) FROM public.careers_job_events), (SELECT count(*) FROM public.careers_public_positions), (SELECT count(*) FROM public.careers_clients),
   (SELECT count(*) FROM public.careers_admin_users), (SELECT count(*) FROM public.careers_candidates), (SELECT count(*) FROM public.careers_applications), (SELECT count(*) FROM public.careers_application_events),
   (SELECT count(*) FROM public.careers_application_documents), (SELECT count(*) FROM public.careers_consents), (SELECT count(*) FROM public.careers_privacy_notices), (SELECT count(*) FROM public.careers_upload_intents),
   (SELECT count(*) FROM public.careers_download_grants), (SELECT count(*) FROM public.careers_erasure_log), (SELECT count(*) FROM public.careers_apply_limits))) AS record_counts,   -- expected 1,2,0,1,1,0,0,0,0,0,0,0,0,0,0
 (SELECT md5(coalesce(string_agg(to_jsonb(j)::text, '|' ORDER BY j.id), '')) FROM (SELECT id, reference, slug, title, status, application_url, published_at, expires_at, created_at, updated_at, updated_by FROM public.careers_jobs) j) AS vacancy_records,   -- expected d298c7094a4ea8024297754a52a64c36
 (SELECT string_agg(application_method||':'||status, ',') FROM public.careers_jobs) AS vacancies,                      -- expected external:draft
 (SELECT string_agg(r.role||':'||r.active||':'||u.email, ',' ORDER BY u.email) FROM public.careers_admin_users r JOIN auth.users u ON u.id = r.user_id) AS careers_staff,   -- expected admin:true:e.baumann@sync-talent.io
 (SELECT count(*) FROM auth.users) AS auth_accounts,                                                                   -- expected 1 (this rehearsal creates no account)
 (SELECT count(*) FROM pg_locks l JOIN pg_class c ON c.oid = l.relation WHERE c.relnamespace='public'::regnamespace AND l.mode LIKE '%Exclusive%' AND l.mode <> 'RowExclusiveLock' AND l.pid <> pg_backend_pid()) AS leftover_locks,  -- expected 0
 (SELECT count(*) FROM pg_prepared_xacts) AS prepared_transactions,                                                    -- expected 0
 (SELECT count(*) FROM pg_extension WHERE extname IN ('pg_cron','pg_net')) AS scheduler_extensions,                    -- expected 0
 (SELECT string_agg(id||':'||public, ',' ORDER BY id) FROM storage.buckets) AS storage_buckets,                        -- expected careers-cv:false,careers-cv-quarantine:false
 (SELECT count(*) FROM storage.objects) AS stored_files;                                                               -- expected 0
