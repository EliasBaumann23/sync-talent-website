-- READ-ONLY post-rollback verification for the hosted rehearsal of Migration A revision 4. SELECT only; changes nothing.
-- Expected values are the read-only snapshot taken on 17 Dec 2026 before the rehearsal and before the four temporary
-- Auth accounts existed. Every column must be true (or 0 where named *_count) once the temporary accounts are removed.
WITH t AS (SELECT c.oid FROM pg_class c WHERE c.relnamespace='public'::regnamespace AND c.relname IN ('careers_admin_users','careers_clients','careers_job_events','careers_jobs','careers_public_positions')),
nt AS (SELECT unnest(ARRAY['careers_privacy_notices','careers_retention_settings','careers_candidates','careers_applications','careers_application_documents','careers_consents','careers_application_notes','careers_application_events','careers_data_requests','careers_erasure_log','careers_email_outbox','careers_apply_limits','careers_upload_intents','careers_download_grants','careers_job_runs']) AS n),
nf AS (SELECT unnest(ARRAY['careers_actor','careers_validate_application','careers_validate_candidate','careers_stamp_staff_row','careers_block_change','careers_guard_note','careers_guard_document','careers_guard_download_grant','careers_app_audit','careers_apply_limit_hit','careers_apply_limits_purge','careers_job_start','careers_job_finish']) AS n)
SELECT
 (SELECT count(*) FROM pg_class c JOIN nt ON nt.n=c.relname WHERE c.relnamespace='public'::regnamespace) AS proposed_tables_count,
 (SELECT count(*) FROM pg_proc p JOIN nf ON nf.n=p.proname WHERE p.pronamespace='public'::regnamespace) AS proposed_functions_count,
 (SELECT count(*) FROM pg_roles WHERE rolname='sync_careers_app_audit_writer') AS temporary_role_count,
 (SELECT count(*) FROM pg_class c WHERE c.relnamespace='public'::regnamespace AND c.relkind='r') = 5 AS only_the_5_existing_tables,
 (SELECT count(*) FROM pg_proc WHERE pronamespace='public'::regnamespace) = 6 AS only_the_6_existing_functions,
 (SELECT count(*) FROM pg_policy) = 14 AS policies_unchanged,
 (SELECT count(*) FROM pg_trigger WHERE NOT tgisinternal) = 16 AS triggers_unchanged,
 (SELECT count(*) FROM pg_index) = 366 AS indexes_unchanged,
 (SELECT count(*) FROM pg_auth_members) = 27 AS role_memberships_unchanged,
 (SELECT string_agg(rolname, ',' ORDER BY 1) FROM pg_roles WHERE rolname LIKE 'sync_careers%') = 'sync_careers_audit_writer,sync_careers_public_reader,sync_careers_role_reader' AS careers_roles_unchanged,
 (SELECT nspacl::text FROM pg_namespace WHERE nspname='public') = '{pg_database_owner=UC/pg_database_owner,=U/pg_database_owner,postgres=U/pg_database_owner,anon=U/pg_database_owner,authenticated=U/pg_database_owner,service_role=U/pg_database_owner,sync_careers_role_reader=U/pg_database_owner,sync_careers_public_reader=U/pg_database_owner,sync_careers_audit_writer=U/pg_database_owner}' AS schema_permissions_unchanged,
 (SELECT md5(string_agg(x, E'\n' ORDER BY x)) FROM (
  SELECT 'f '||p.oid::regprocedure||' '||pg_get_userbyid(p.proowner)||' '||coalesce(p.proacl::text,'')||' '||p.prosecdef||' '||coalesce(p.proconfig::text,'')||' '||md5(p.prosrc) AS x FROM pg_proc p
   WHERE p.pronamespace='public'::regnamespace AND p.proname IN ('careers_public_jobs','careers_public_payload','careers_role','careers_sync_public_and_audit','careers_touch','careers_validate_job')
  UNION ALL SELECT 't '||c.relname||' '||pg_get_userbyid(c.relowner)||' '||coalesce(c.relacl::text,'')||' '||c.relrowsecurity||c.relforcerowsecurity FROM pg_class c WHERE c.oid IN (SELECT oid FROM t)
  UNION ALL SELECT 'c '||a.attrelid::regclass||' '||a.attname||' '||format_type(a.atttypid,a.atttypmod)||' '||a.attnotnull||' '||coalesce(a.attacl::text,'')||' '||coalesce(pg_get_expr(d.adbin,d.adrelid),'')
   FROM pg_attribute a LEFT JOIN pg_attrdef d ON d.adrelid=a.attrelid AND d.adnum=a.attnum WHERE a.attrelid IN (SELECT oid FROM t) AND a.attnum>0 AND NOT a.attisdropped
  UNION ALL SELECT 'p '||p.polrelid::regclass||' '||p.polname||' '||p.polcmd::text||' '||p.polroles::regrole[]::text||' '||coalesce(pg_get_expr(p.polqual,p.polrelid),'')||' '||coalesce(pg_get_expr(p.polwithcheck,p.polrelid),'') FROM pg_policy p WHERE p.polrelid IN (SELECT oid FROM t)
  UNION ALL SELECT 'g '||g.tgrelid::regclass||' '||g.tgname||' '||g.tgenabled::text||' '||pg_get_triggerdef(g.oid) FROM pg_trigger g WHERE g.tgrelid IN (SELECT oid FROM t) AND NOT g.tgisinternal
  UNION ALL SELECT 'k '||k.conrelid::regclass||' '||k.conname||' '||pg_get_constraintdef(k.oid) FROM pg_constraint k WHERE k.conrelid IN (SELECT oid FROM t)
  UNION ALL SELECT 'i '||pg_get_indexdef(i.indexrelid) FROM pg_index i WHERE i.indrelid IN (SELECT oid FROM t)
  UNION ALL SELECT 'r '||r.rolname||r.rolcanlogin||r.rolsuper||r.rolbypassrls||r.rolcreaterole||r.rolcreatedb||r.rolinherit FROM pg_roles r WHERE r.rolname IN ('sync_careers_role_reader','sync_careers_public_reader','sync_careers_audit_writer','anon','authenticated','service_role','authenticator','postgres')
  UNION ALL SELECT 'm '||m.roleid::regrole||' '||m.member::regrole||' '||m.admin_option||m.inherit_option||m.set_option FROM pg_auth_members m
   WHERE m.roleid::regrole::text IN ('sync_careers_role_reader','sync_careers_public_reader','sync_careers_audit_writer','anon','authenticated','service_role')
  UNION ALL SELECT 'd '||d.defaclrole::regrole||' '||d.defaclnamespace::regnamespace||' '||d.defaclobjtype::text||' '||d.defaclacl::text FROM pg_default_acl d) q) = '62c6c2108d945d142d3ca750588afc94' AS existing_objects_and_permissions_unchanged,
 (SELECT md5(coalesce(string_agg(x, E'\n' ORDER BY x),'')) FROM (
   SELECT 'j'||row_to_json(j)::text x FROM public.careers_jobs j UNION ALL SELECT 'c'||row_to_json(c)::text FROM public.careers_clients c UNION ALL SELECT 'e'||row_to_json(e)::text FROM public.careers_job_events e
   UNION ALL SELECT 'p'||row_to_json(p)::text FROM public.careers_public_positions p UNION ALL SELECT 'a'||row_to_json(a)::text FROM public.careers_admin_users a) q) = '5be3f7ca87322d02266b90e1bb4b1316' AS existing_records_unchanged,
 (SELECT count(*) FROM public.careers_jobs WHERE slug LIKE 'rehearsal-%') + (SELECT count(*) FROM public.careers_clients WHERE name = 'Secret Client') + (SELECT count(*) FROM public.careers_public_positions WHERE slug LIKE 'rehearsal-%') AS fictional_records_count,
 (SELECT count(*) FROM auth.users WHERE email LIKE 'rehearsal-%@example.invalid') AS temporary_accounts_count,
 (SELECT count(*) FROM auth.users) = 1 AS only_the_administrator_account_exists,
 (SELECT md5(string_agg(u.id::text||coalesce(u.email,'')||coalesce(u.email_confirmed_at::text,'')||md5(coalesce(u.encrypted_password,''))||coalesce(u.banned_until::text,'')||coalesce(u.deleted_at::text,'')||coalesce(u.role,''), ',' ORDER BY u.id)) FROM auth.users u) = 'b4699d42dc0a076f50b9b6a02c19026f' AS administrator_account_unchanged,
 (SELECT count(*) FROM public.careers_admin_users) = 1 AS only_the_administrator_role_exists;
