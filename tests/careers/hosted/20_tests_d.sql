-- ===== EXISTING CAREERS FUNCTIONALITY WITH MIGRATION A IN PLACE (the 12 earlier tests, E01-E12) =====
SELECT pg_temp.test('E01', $t$
 DECLARE t text; BEGIN FOREACH t IN ARRAY ARRAY['careers_clients','careers_jobs','careers_admin_users','careers_job_events','careers_public_positions'] LOOP PERFORM pg_temp.f('n', 'select * from public.'||t, 'permission denied'); END LOOP; END;
$t$);
SELECT pg_temp.test('E02', $t$
 PERFORM pg_temp.f('n', $q$insert into public.careers_jobs(slug,title) values('rehearsal-bad','Bad')$q$, 'permission denied');
 PERFORM pg_temp.f('n', $q$update public.careers_jobs set title='Bad'$q$, 'permission denied'); PERFORM pg_temp.f('n', 'delete from public.careers_jobs', 'permission denied');
$t$);
SELECT pg_temp.test('E03', $t$
 DECLARE t text; BEGIN FOREACH t IN ARRAY ARRAY['careers_clients','careers_jobs','careers_admin_users','careers_job_events'] LOOP PERFORM pg_temp.eq('aO', 'select count(*) from public.'||t, '0'); END LOOP; END;
 PERFORM pg_temp.f('aO', $q$insert into public.careers_jobs(slug,title) values('rehearsal-outsider','Bad')$q$, 'Authorized Careers role required');
$t$);
SELECT pg_temp.test('E04', $t$
 DECLARE cv text[]; BEGIN
 PERFORM pg_temp.x('aE', $q$insert into public.careers_jobs(slug,title) values('rehearsal-editor-draft','Draft')$q$);
 PERFORM pg_temp.x('aE', $q$update public.careers_jobs set summary='Draft content' where slug='rehearsal-editor-draft'$q$);
 FOREACH cv SLICE 1 IN ARRAY ARRAY[['client_visibility',$q$'named'$q$],['client_publication_approved','true'],['public_company_name',$q$'Name'$q$],['public_company_website',$q$'https://example.com'$q$],
  ['public_company_logo_url',$q$'https://example.com/logo.png'$q$],['salary_visibility','true'],['client_id',$q$'{CL}'$q$],['status',$q$'active'$q$]] LOOP
  PERFORM pg_temp.f('aE', format($q$update public.careers_jobs set %s=%s where slug='rehearsal-editor-draft'$q$, cv[1], cv[2]), ''); END LOOP; END;
 PERFORM pg_temp.f('aE', $q$update public.careers_admin_users set role='admin'$q$, 'permission denied');
 PERFORM pg_temp.f('aE', $q$insert into public.careers_admin_users(user_id,role) values('{O}','admin')$q$, 'permission denied');
$t$);
SELECT pg_temp.test('E05', $t$
 DECLARE r text; BEGIN FOREACH r IN ARRAY ARRAY['aA','aE'] LOOP
  PERFORM pg_temp.f(r, $q$update public.careers_job_events set event_type='forged'$q$, 'permission denied'); PERFORM pg_temp.f(r, 'delete from public.careers_job_events', 'permission denied');
  PERFORM pg_temp.f(r, $q$insert into public.careers_job_events(job_id,event_type) values(gen_random_uuid(),'forged')$q$, 'permission denied'); PERFORM pg_temp.f(r, 'truncate public.careers_job_events', 'permission denied'); END LOOP; END;
$t$);
SELECT pg_temp.test('E06', $t$
 PERFORM pg_temp.mj('redaction');
 PERFORM pg_temp.eq('n', $q$select public.careers_public_jobs('rehearsal-redaction')$q$, '[]');
 PERFORM pg_temp.x('aA', $q$update public.careers_jobs set status='active' where slug='rehearsal-redaction'$q$);
 PERFORM pg_temp.eq('n', $q$select (p->>'slug' = 'rehearsal-redaction' and coalesce(p->>'public_company_name', p->>'public_company_website', p->>'public_company_logo_url', p->>'salary_min', p->>'salary_max', p->>'salary_currency', p->>'salary_period', p->>'salary_notes') is null
  and not p ?| array['client_id','id','internal_notes','created_by','updated_by'] and p::text !~ 'Secret Client|secret\.example|Hidden note')::text from (select public.careers_public_jobs('rehearsal-redaction')->0 as p) q$q$, 'true');
$t$);
SELECT pg_temp.test('E07', $t$
 DECLARE cv text[]; BEGIN PERFORM pg_temp.mj('leak-check');
 FOREACH cv SLICE 1 IN ARRAY ARRAY[['industry','Secret Client'],['remote_eligibility','https://secret.example'],['application_instructions','Private note'],['summary','{CL}']] LOOP
  PERFORM pg_temp.f('aA', format($q$update public.careers_jobs set %s='%s',status='active' where slug='rehearsal-leak-check'$q$, cv[1], cv[2]), 'Private client information found'); END LOOP; END;
$t$);
SELECT pg_temp.test('E08', $t$
 DECLARE s text; BEGIN PERFORM pg_temp.mj('salary');
 FOREACH s IN ARRAY ARRAY['salary_min=null','salary_max=null','salary_min=-1','salary_max=99',$q$salary_min='NaN'$q$,$q$salary_max='Infinity'$q$,'salary_currency=null',$q$salary_period='INVALID'$q$,'salary_min=null,salary_max=null,salary_visibility=true'] LOOP
  PERFORM pg_temp.f('aA', 'update public.careers_jobs set '||s||$q$ where slug='rehearsal-salary'$q$, 'alary'); END LOOP; END;
 PERFORM pg_temp.x('aA', $q$update public.careers_jobs set salary_max=salary_min where slug='rehearsal-salary'$q$);
 PERFORM pg_temp.x('aA', $q$update public.careers_jobs set salary_min=null,salary_max=null where slug='rehearsal-salary'$q$);
$t$);
SELECT pg_temp.test('E09', $t$
 PERFORM pg_temp.mj('named');
 PERFORM pg_temp.x('aA', $q$update public.careers_jobs set client_visibility='named' where slug='rehearsal-named'$q$);
 PERFORM pg_temp.f('aA', $q$update public.careers_jobs set status='active' where slug='rehearsal-named'$q$, 'Named clients require separate Admin publication approval');
 PERFORM pg_temp.x('aA', $q$update public.careers_jobs set client_publication_approved=true,status='active' where slug='rehearsal-named'$q$);
 PERFORM pg_temp.eq('n', $q$select (public.careers_public_jobs('rehearsal-named')::text like '%Secret Client%')::text$q$, 'true');
 PERFORM pg_temp.f('aA', $q$update public.careers_jobs set public_company_name='Changed' where slug='rehearsal-named'$q$, 'Named clients require separate Admin publication approval');
 PERFORM pg_temp.x('aA', $q$update public.careers_jobs set status='on_hold',public_company_name='Changed' where slug='rehearsal-named'$q$);
 PERFORM pg_temp.eq('aA', $q$select client_publication_approved::text from public.careers_jobs where slug='rehearsal-named'$q$, 'false');
$t$);
SELECT pg_temp.test('E10', $t$
 DECLARE s text; BEGIN PERFORM pg_temp.mj('lifecycle');
 PERFORM pg_temp.eq('aA', $q$select (published_at is null)::text from public.careers_jobs where slug='rehearsal-lifecycle'$q$, 'true');
 PERFORM pg_temp.x('aA', $q$update public.careers_jobs set status='active' where slug='rehearsal-lifecycle'$q$);
 PERFORM pg_temp.sv('first', 'aA', $q$select published_at from public.careers_jobs where slug='rehearsal-lifecycle'$q$);
 PERFORM pg_temp.x('aA', $q$update public.careers_jobs set published_at=now()-interval '1 year' where slug='rehearsal-lifecycle'$q$);
 PERFORM pg_temp.eq('aA', $q$select published_at from public.careers_jobs where slug='rehearsal-lifecycle'$q$, '{first}');
 FOREACH s IN ARRAY ARRAY['on_hold','active','closed','active','archived'] LOOP
  PERFORM pg_temp.x('aA', format($q$update public.careers_jobs set status='%s' where slug='rehearsal-lifecycle'$q$, s));
  PERFORM pg_temp.eq('aA', $q$select published_at from public.careers_jobs where slug='rehearsal-lifecycle'$q$, '{first}');
  PERFORM pg_temp.eq('n', $q$select jsonb_array_length(public.careers_public_jobs('rehearsal-lifecycle'))$q$, CASE WHEN s = 'active' THEN '1' ELSE '0' END); END LOOP; END;
 PERFORM pg_temp.eq('aA', $q$select string_agg(event_type, ',' order by event_type) from public.careers_job_events where job_id=(select id from public.careers_jobs where slug='rehearsal-lifecycle')$q$, 'archived,closed,created,paused,published,reactivated,reactivated,updated');
 PERFORM pg_temp.f('aA', $q$update public.careers_jobs set slug='rehearsal-new-lifecycle' where slug='rehearsal-lifecycle'$q$, 'permanent');
$t$);
SELECT pg_temp.test('E11', $t$
 PERFORM pg_temp.mj('expiry');
 PERFORM pg_temp.f('aA', $q$update public.careers_jobs set status='active',expires_at=now()-interval '1 second' where slug='rehearsal-expiry'$q$, 'Expiration must be in the future');
 PERFORM pg_temp.x('aA', $q$update public.careers_jobs set status='active',expires_at=now()+interval '1 hour' where slug='rehearsal-expiry'$q$);
 PERFORM pg_temp.eq('n', $q$select jsonb_array_length(public.careers_public_jobs('rehearsal-expiry'))$q$, '1');
 PERFORM pg_temp.x('p', $q$update public.careers_public_positions set expires_at=now()-interval '1 second' where slug='rehearsal-expiry'$q$);
 PERFORM pg_temp.eq('n', $q$select public.careers_public_jobs('rehearsal-expiry')$q$, '[]');
$t$);
SELECT pg_temp.test('E12', $t$
 DECLARE t text; BEGIN
 PERFORM pg_temp.eq('p', $q$select string_agg(p.proname||':'||r.rolname,',' order by p.proname) from pg_proc p join pg_roles r on r.oid=p.proowner where p.prosecdef and p.pronamespace='public'::regnamespace and p.proname<>'careers_app_audit'$q$,
  'careers_public_jobs:sync_careers_public_reader,careers_role:sync_careers_role_reader,careers_sync_public_and_audit:sync_careers_audit_writer');
 PERFORM pg_temp.eq('p', $q$select count(*) from pg_roles where rolname like 'sync_careers_%' and (rolcanlogin or rolbypassrls or rolsuper or rolcreaterole or rolcreatedb)$q$, '0');
 PERFORM pg_temp.eq('p', $q$select count(*) from pg_proc where prosecdef and pronamespace='public'::regnamespace and proconfig is distinct from ARRAY['search_path=pg_catalog']$q$, '0');
 FOREACH t IN ARRAY ARRAY['careers_jobs','careers_clients','careers_job_events'] LOOP PERFORM pg_temp.eq('p', format($q$select has_table_privilege('sync_careers_public_reader','public.%s','SELECT')::text$q$, t), 'false'); END LOOP; END;
 PERFORM pg_temp.eq('n', 'select (jsonb_array_length(public.careers_public_jobs())<=100)::text', 'true');
$t$);
-- ===== HOSTED-SPECIFIC CHECKS (effective and inherited privileges, ownership, existing objects) =====
SELECT pg_temp.test('X1', $t$
 PERFORM pg_temp.eq('p', $q$select string_agg(distinct coalesce(r.rolname,'PUBLIC'), ',' order by coalesce(r.rolname,'PUBLIC')) from pg_class c cross join lateral aclexplode(c.relacl) a left join pg_roles r on r.oid=a.grantee where c.relnamespace='public'::regnamespace and c.relname = any(pg_temp.nt())$q$,
  'authenticated,'||current_user||',service_role,sync_careers_app_audit_writer');
 PERFORM pg_temp.eq('p', $q$select count(*) from pg_class c where c.relnamespace='public'::regnamespace and c.relname = any(pg_temp.nt()) and pg_get_userbyid(c.relowner) <> current_user$q$, '0');
 PERFORM pg_temp.eq('p', $q$select count(*) from pg_attribute a join pg_class c on c.oid=a.attrelid cross join lateral aclexplode(a.attacl) x left join pg_roles r on r.oid=x.grantee where c.relnamespace='public'::regnamespace and c.relname = any(pg_temp.nt()) and coalesce(r.rolname,'PUBLIC') not in ('authenticated','service_role')$q$, '0');
$t$);
SELECT pg_temp.test('X2', $t$
 DECLARE r text; BEGIN FOR r IN SELECT rolname FROM pg_roles WHERE rolname IN ('anon','authenticator','sync_careers_role_reader','sync_careers_public_reader','sync_careers_audit_writer') LOOP
  PERFORM pg_temp.c((SELECT count(*) FROM pg_class c WHERE c.relnamespace='public'::regnamespace AND c.relname = any(pg_temp.nt()) AND (has_table_privilege(r, c.oid, 'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER') OR has_any_column_privilege(r, c.oid, 'SELECT,INSERT,UPDATE,REFERENCES'))) = 0, 'role '||r||' holds an effective privilege on a candidate table');
 END LOOP; END;
 PERFORM pg_temp.info('roles with effective privileges, inheritance included: '||(SELECT string_agg(rolname, ',' ORDER BY rolname) FROM pg_roles r WHERE EXISTS (SELECT 1 FROM pg_class c WHERE c.relnamespace='public'::regnamespace AND c.relname = any(pg_temp.nt()) AND has_table_privilege(r.rolname, c.oid, 'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER'))));
$t$);
SELECT pg_temp.test('X3', $t$
 PERFORM pg_temp.eq('p', $q$select count(*) from pg_auth_members m where (m.roleid = 'sync_careers_app_audit_writer'::regrole and (m.set_option or m.inherit_option)) or m.member = 'sync_careers_app_audit_writer'::regrole$q$, '0');
 PERFORM pg_temp.info('audit writer role memberships left: '||(SELECT coalesce(string_agg(m.member::regrole||' admin='||m.admin_option||' inherit='||m.inherit_option||' set='||m.set_option, ','), 'none') FROM pg_auth_members m WHERE m.roleid = 'sync_careers_app_audit_writer'::regrole));
 PERFORM pg_temp.eq('p', $q$select string_agg(p.proname, ',' order by p.proname) from pg_proc p where p.pronamespace='public'::regnamespace and pg_get_userbyid(p.proowner)='sync_careers_app_audit_writer'$q$, 'careers_app_audit');
 PERFORM pg_temp.eq('p', $q$select count(*) from pg_class c where pg_get_userbyid(c.relowner)='sync_careers_app_audit_writer'$q$, '0');
 PERFORM pg_temp.eq('p', $q$select string_agg(distinct coalesce(r.rolname,'PUBLIC'), ',' order by coalesce(r.rolname,'PUBLIC')) from pg_proc p cross join lateral aclexplode(p.proacl) a left join pg_roles r on r.oid=a.grantee where p.pronamespace='public'::regnamespace and p.proname in ('careers_apply_limit_hit','careers_apply_limits_purge','careers_job_start','careers_job_finish')$q$, current_user||',service_role');
 PERFORM pg_temp.info('members of authenticated/service_role/anon: '||(SELECT string_agg(m.member::regrole||'>'||m.roleid::regrole||CASE WHEN m.inherit_option THEN '(inherits)' ELSE '' END, ',' ORDER BY 1) FROM pg_auth_members m WHERE m.roleid::regrole::text IN ('anon','authenticated','service_role')));
$t$);
SELECT pg_temp.test('X4', $t$
 PERFORM pg_temp.c(pg_temp.sub('{fp0}') = pg_temp.sub('{fpre}'), 'existing objects at the start of the transaction differ from the pre-rehearsal read-only fingerprint: '||pg_temp.sub('{fp0}'));
 PERFORM pg_temp.c(pg_temp.fp0() = pg_temp.sub('{fp0}'), 'existing Careers objects changed: '||pg_temp.fp0()||' vs '||pg_temp.sub('{fp0}'));
 PERFORM pg_temp.info('existing-object fingerprint: pre-rehearsal '||pg_temp.sub('{fpre}')||', at start '||pg_temp.sub('{fp0}')||' after '||pg_temp.fp0());
 PERFORM pg_temp.info('new-object fingerprint (15 tables, 13 functions: columns, constraints, indexes, policies, triggers, owners, grants, function bodies) '||pg_temp.fp(pg_temp.nt(), ARRAY['careers_actor','careers_validate_application','careers_validate_candidate','careers_stamp_staff_row','careers_block_change','careers_guard_note','careers_guard_document','careers_guard_download_grant','careers_app_audit','careers_apply_limit_hit','careers_apply_limits_purge','careers_job_start','careers_job_finish'], false));
 PERFORM pg_temp.info('schema public ACL entries added: '||(SELECT coalesce(string_agg(a, ','), 'none') FROM (SELECT unnest(nspacl)::text AS a FROM pg_namespace WHERE nspname='public' EXCEPT SELECT unnest(pg_temp.sub('{nsacl0}')::text[])) q));
 PERFORM pg_temp.info('ran as '||current_user||' (session '||session_user||', superuser '||(SELECT rolsuper FROM pg_roles WHERE rolname=current_user)||'), PostgreSQL '||current_setting('server_version'));
$t$);
