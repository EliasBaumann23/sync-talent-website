-- READ-ONLY. Run after the hosted rollback rehearsal of Migration C (every "expected" below is the rolled-back state),
-- and again after a permanent execution (then the values marked [C] apply instead). Changes nothing.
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
 ) q) AS fingerprint,                                    -- expected 797c01db22ed77be5be29cf5815090b2 (590 lines)  [C: the hosted rehearsal's "AFTER MIGRATION C" value]
 current_setting('search_path') AS search_path,          -- expected "$user", public
 (SELECT count(*) FROM pg_attribute a JOIN pg_class c ON c.oid=a.attrelid WHERE c.relnamespace='public'::regnamespace AND NOT a.attisdropped
   AND (c.relname, a.attname) IN (('careers_upload_intents','token_sha256'),('careers_upload_intents','payload_sha256'),('careers_application_documents','inspection_sha256'),('careers_application_documents','scan_sha256'))) AS new_columns,   -- expected 0  [C: 4]
 (SELECT count(*) FROM pg_proc WHERE pronamespace='public'::regnamespace AND proname IN ('careers_use_download_grant','careers_upload_intent_open','careers_submit_application','careers_record_document_checks','careers_erase_application_links')) AS new_functions,   -- expected 0  [C: 5]
 (SELECT count(*) FROM pg_trigger WHERE tgname='careers_erase_application_links' AND NOT tgisinternal) AS erasure_trigger,                                  -- expected 0  [C: 1]
 has_column_privilege('service_role','public.careers_application_events','candidate_id','UPDATE') AS backend_link_erasure_permission,                 -- expected false  [C: true]
 (SELECT count(*) FROM pg_roles WHERE rolname='sync_careers_grant_consumer') AS new_role,                              -- expected 0  [C: 1]
 (SELECT count(*) FROM pg_policy WHERE polname='careers_grants_use_own') AS staff_direct_use_policy,                   -- expected 1  [C: 0]
 has_column_privilege('authenticated','public.careers_download_grants','used_at','UPDATE') AS staff_direct_use_permission,   -- expected true  [C: false]
 (SELECT string_agg(proname||'='||md5(replace(prosrc, chr(13), '')), ', ' ORDER BY proname) FROM pg_proc WHERE pronamespace='public'::regnamespace
   AND proname IN ('careers_validate_application','careers_validate_candidate','careers_stamp_staff_row','careers_guard_document','careers_guard_download_grant','careers_block_change')) AS replaced_functions,
   -- expected careers_block_change=24ccfea7f9c6380d2b91b1bcb91fe18d, careers_guard_document=d86bd21664ae257adc10213f77b10be3, careers_guard_download_grant=0db82766d2c28d52207b57a7db69104c, careers_stamp_staff_row=c6b308d4ceb647b74f9dbe0f7b0506f6,
   --          careers_validate_application=719db4e62bf7922ba2fa128daf6b694e, careers_validate_candidate=9a0f0784793a477b32758e66dd8681ca   [C, revision 3: careers_block_change=9bc03565a13c1c853451ed6416225090,
   --          careers_guard_document=cf5ba963e8ca3d1d31095f9fa001efab, careers_guard_download_grant=7539ca42421b53821538bbf18e563103, careers_stamp_staff_row=3a776c94f91f53ef61fca86e1e036030,
   --          careers_validate_application=a3f5858c2dd9b4510968da0393ddfa73, careers_validate_candidate=997bbba26e6c19990eaf0dac6d959d8d]
 (SELECT btrim(prosrc) FROM pg_proc WHERE pronamespace='public'::regnamespace AND proname='careers_native_applications_enabled') AS native_switch,   -- expected SELECT false (before and after)
 (SELECT count(*) FROM public.careers_jobs WHERE slug LIKE 'rehearsal-%') AS rehearsal_vacancies,                      -- expected 0
 (SELECT count(*) FROM public.careers_clients WHERE name = 'Secret Client') AS rehearsal_clients,                      -- expected 0
 (SELECT concat_ws(',', (SELECT count(*) FROM public.careers_jobs), (SELECT count(*) FROM public.careers_job_events), (SELECT count(*) FROM public.careers_public_positions), (SELECT count(*) FROM public.careers_clients),
   (SELECT count(*) FROM public.careers_admin_users), (SELECT count(*) FROM public.careers_candidates), (SELECT count(*) FROM public.careers_applications), (SELECT count(*) FROM public.careers_application_events),
   (SELECT count(*) FROM public.careers_application_documents), (SELECT count(*) FROM public.careers_consents), (SELECT count(*) FROM public.careers_privacy_notices), (SELECT count(*) FROM public.careers_upload_intents),
   (SELECT count(*) FROM public.careers_download_grants), (SELECT count(*) FROM public.careers_erasure_log), (SELECT count(*) FROM public.careers_apply_limits))) AS record_counts,   -- expected 1,2,0,1,1,0,0,0,0,0,0,0,0,0,0
 (SELECT md5(coalesce(string_agg(to_jsonb(j)::text, '|' ORDER BY j.id), '')) FROM (SELECT id, reference, slug, title, status, application_url, published_at, expires_at, created_at, updated_at, updated_by FROM public.careers_jobs) j) AS vacancy_records,   -- expected d298c7094a4ea8024297754a52a64c36
 (SELECT string_agg(application_method||':'||status, ',') FROM public.careers_jobs) AS vacancies,                      -- expected external:draft
 (SELECT string_agg(r.role||':'||r.active||':'||u.email, ',' ORDER BY u.email) FROM public.careers_admin_users r JOIN auth.users u ON u.id = r.user_id) AS careers_staff,   -- expected admin:true:e.baumann@sync-talent.io
 (SELECT count(*) FROM auth.users) AS auth_accounts,                                                                   -- expected 1 once the temporary accounts are deleted
 (SELECT count(*) FROM auth.users WHERE email LIKE 'rehearsal-%@example.invalid') AS temporary_accounts,               -- expected 0 once deleted
 (SELECT string_agg(rolname, ',' ORDER BY rolname) FROM pg_roles WHERE rolname LIKE 'sync\_careers\_%') AS careers_roles,
   -- expected sync_careers_app_audit_writer,sync_careers_audit_writer,sync_careers_public_reader,sync_careers_role_reader  [C: plus sync_careers_grant_consumer]
 (SELECT count(*) FROM pg_locks l JOIN pg_class c ON c.oid = l.relation WHERE c.relnamespace='public'::regnamespace AND l.mode LIKE '%Exclusive%' AND l.mode <> 'RowExclusiveLock' AND l.pid <> pg_backend_pid()) AS leftover_locks,  -- expected 0
 (SELECT count(*) FROM pg_prepared_xacts) AS prepared_transactions,                                                    -- expected 0
 (SELECT count(*) FROM pg_extension WHERE extname IN ('pg_cron','pg_net')) AS scheduler_extensions,                    -- expected 0
 (SELECT count(*) FROM storage.buckets) AS storage_buckets;                                                            -- expected 0
