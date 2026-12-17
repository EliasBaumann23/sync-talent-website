-- ===== ACCEPTANCE TESTS 18-32 =====
SELECT pg_temp.test('18', $t$
 DECLARE s text; p text := '22222222-2222-4222-8222-222222222222/33333333-3333-4333-8333-33333333333'; BEGIN PERFORM pg_temp.app('a');
 PERFORM pg_temp.sv('d', 's', $q${DI}) values('{a}','22222222-2222-4222-8222-222222222222/33333333-3333-4333-8333-333333333333','cv.pdf','pdf',1024,repeat('d',64)) returning id$q$);
 PERFORM pg_temp.eq('s', $q$select bucket||'|'||inspection_status||'|'||scan_status from public.careers_application_documents where id='{d}'$q$, 'careers-cv-quarantine|pending|pending');
 PERFORM pg_temp.eq('aE', $q$select inspection_status||'|'||scan_status from public.careers_application_documents where id='{d}'$q$, 'pending|pending');
 FOREACH s IN ARRAY ARRAY['storage_path','sha256','bucket','scan_engine','inspection_engine','*'] LOOP PERFORM pg_temp.f('aA', 'select '||s||' from public.careers_application_documents', 'permission denied'); END LOOP;
 PERFORM pg_temp.f('aA', $q${U}scan_status='clean' where id='{d}'$q$, 'permission denied');
 PERFORM pg_temp.f('aA', $q${U}inspection_status='passed' where id='{d}'$q$, 'permission denied');
 FOREACH s IN ARRAY ARRAY[$q${REL}$q$, $q$bucket='careers-cv'$q$, 'released_at=now()', $q$inspection_status='passed'$q$, $q$scan_status='clean'$q$] LOOP
  PERFORM pg_temp.f('s', '{U}'||s||$q$ where id='{d}'$q$, 'violates check constraint'); END LOOP;
 PERFORM pg_temp.x('s', $q${U}inspection_status='passed', inspection_engine='pdf-structure-v1' where id='{d}'$q$);
 FOREACH s IN ARRAY ARRAY[$q$'pending'$q$, $q$'infected', scan_engine='clamav'$q$, $q$'failed'$q$] LOOP
  PERFORM pg_temp.f('s', $q${U}bucket='careers-cv', scan_status=$q$||s||$q$, released_at=now() where id='{d}'$q$, 'violates check constraint'); END LOOP;
 PERFORM pg_temp.f('s', $q${U}{REL} where id='{d}'$q$, 'violates check constraint');
 PERFORM pg_temp.x('s', $q${U}scan_status='clean', scan_engine='clamav' where id='{d}'$q$);
 PERFORM pg_temp.x('s', $q${U}{REL} where id='{d}'$q$);
 PERFORM pg_temp.eq('s', $q$select (inspected_at is not null)||'|'||(scanned_at is not null)||'|'||(released_at is not null) from public.careers_application_documents where id='{d}'$q$, 'true|true|true');
 PERFORM pg_temp.f('s', $q${DI}) values('{a}','$q$||p||$q$4','big.pdf','pdf',10485761,repeat('d',64))$q$, 'violates check constraint');
 PERFORM pg_temp.f('s', $q${DI}) values('{a}','cv/ana-ficticia.pdf','cv.pdf','pdf',10,repeat('d',64))$q$, 'violates check constraint');
 PERFORM pg_temp.f('s', $q${DI}) values('{a}','$q$||p||$q$5','cv.exe','exe',10,repeat('d',64))$q$, 'violates check constraint');
 PERFORM pg_temp.f('s', $q${DI}) values('{a}','$q$||p||$q$6','cv.docx','docx',10,repeat('d',64))$q$, 'violates check constraint'); END;
 PERFORM pg_temp.f('s', $q${U}scan_engine='other' where id='{d}'$q$, 'A scan verdict is final');
 PERFORM pg_temp.f('s', $q${U}inspection_engine='other' where id='{d}'$q$, 'An inspection result is final');
 PERFORM pg_temp.f('s', $q${U}released_at=now()-interval '1 day' where id='{d}'$q$, 'A release cannot be altered');
 PERFORM pg_temp.eq('s', $q${EV} application_id='{a}' and event_type like 'document_%'$q$, 'document_inspection_passed,document_received,document_released,document_scan_clean');
$t$);
SELECT pg_temp.test('19', $t$
 DECLARE i int; BEGIN FOR i IN 1..3 LOOP PERFORM pg_temp.eq('s', $q$select public.careers_apply_limit_hit('email:$q$||repeat('e',64)||$q$','1 hour',2)::text$q$, CASE WHEN i < 3 THEN 'true' ELSE 'false' END); END LOOP; END;
 PERFORM pg_temp.f('s', $q$select public.careers_apply_limit_hit('203.0.113.9','1 hour',2)$q$, 'violates check constraint');
 PERFORM pg_temp.f('s', $q$select public.careers_apply_limit_hit('ana@example.invalid','1 hour',2)$q$, 'violates check constraint');
 PERFORM pg_temp.f('s', $q$select public.careers_apply_limit_hit('email:$q$||repeat('e',64)||$q$','1 second',2)$q$, 'Invalid limit window');
$t$);
SELECT pg_temp.test('20', $t$
 DECLARE i int; y int := 0; BEGIN FOR i IN 1..40 LOOP IF pg_temp.v('s', $q$select public.careers_apply_limit_hit('ip:$q$||repeat('f',64)||$q$','1 day',25)::text$q$) = 'true' THEN y := y + 1; END IF; END LOOP;
 PERFORM pg_temp.c(y = 25, 'sequential: allowed '||y||' of 40, expected 25'); END;
 PERFORM pg_temp.eq('s', $q$select sum(hits) from public.careers_apply_limits where bucket='ip:$q$||repeat('f',64)||$q$'$q$, '40');
 PERFORM pg_temp.ne('16 parallel sessions NOT EXECUTED: a rolled-back transaction is one session');
$t$);
SELECT pg_temp.test('21', $t$
 PERFORM pg_temp.x('s', $q$insert into public.careers_apply_limits(bucket,window_start,hits,expires_at) values('ip:$q$||repeat('9',64)||$q$',now()-interval '3 days',4,now()-interval '1 day'),('ip:$q$||repeat('9',64)||$q$',now(),1,now()+interval '1 day')$q$);
 PERFORM pg_temp.c(pg_temp.v('s', 'select public.careers_apply_limits_purge()')::int >= 1, 'purge removed nothing');
 PERFORM pg_temp.eq('s', $q$select count(*) from public.careers_apply_limits where bucket='ip:$q$||repeat('9',64)||$q$'$q$, '1');
$t$);
SELECT pg_temp.test('22', $t$
 PERFORM pg_temp.app('a');
 PERFORM pg_temp.x('s', $q$insert into public.careers_email_outbox(application_id,kind) values('{a}','candidate_confirmation'),('{a}','team_notification')$q$);
 PERFORM pg_temp.f('s', $q$insert into public.careers_email_outbox(application_id,kind) values('{a}','candidate_confirmation')$q$, 'duplicate key');
 PERFORM pg_temp.eq('aE', $q$select count(*) from (select status from public.careers_email_outbox where application_id='{a}') q$q$, '2');
 PERFORM pg_temp.f('aA', 'select provider_message_id from public.careers_email_outbox', 'permission denied');
 PERFORM pg_temp.f('aA', $q$update public.careers_email_outbox set status='sent'$q$, 'permission denied');
 PERFORM pg_temp.eq('p', $q$select count(*) from pg_attribute where attrelid='public.careers_email_outbox'::regclass and attnum>0 and attname ~ 'email|recipient|body|subject|attachment'$q$, '0');
$t$);
SELECT pg_temp.test('23', $t$
 PERFORM pg_temp.app('a');
 PERFORM pg_temp.f('aE', $q$insert into public.careers_data_requests(candidate_id,request_type) values('{a_c}','deletion') returning id$q$, 'row-level security');
 PERFORM pg_temp.sv('r', 'aA', $q$insert into public.careers_data_requests(candidate_id,request_type) values('{a_c}','deletion') returning id$q$);
 PERFORM pg_temp.eq('aE', 'select count(*) from public.careers_data_requests', '0');
 PERFORM pg_temp.x('aA', $q$update public.careers_data_requests set status='completed', outcome_note='Fictional outcome' where id='{r}'$q$);
 PERFORM pg_temp.eq('s', $q$select (completed_at is not null)||'|'||handled_by||'|'||created_by from public.careers_data_requests where id='{r}'$q$, 'true|{A}|{A}');
 PERFORM pg_temp.f('aA', $q$update public.careers_data_requests set request_type='access' where id='{r}'$q$, 'permission denied');
 PERFORM pg_temp.eq('s', $q${EV} candidate_id='{a_c}' and event_type like 'data_request%'$q$, 'data_request_completed,data_request_opened');
$t$);
SELECT pg_temp.test('24', $t$
 PERFORM pg_temp.eq('s', $q$select recruitment_months||'|'||talent_pool_months from public.careers_retention_settings$q$, '12|24');
 PERFORM pg_temp.eq('aE', 'update public.careers_retention_settings set recruitment_months=1 returning id', '');
 PERFORM pg_temp.f('aA', 'update public.careers_retention_settings set recruitment_months=0', 'violates check constraint');
 PERFORM pg_temp.x('aA', 'update public.careers_retention_settings set recruitment_months=18');
 PERFORM pg_temp.eq('s', $q$select recruitment_months||'|'||updated_by from public.careers_retention_settings$q$, '18|{A}');
 PERFORM pg_temp.x('aA', 'update public.careers_retention_settings set recruitment_months=12');
 PERFORM pg_temp.f('s', 'insert into public.careers_retention_settings(id) values(true)', 'permission denied');
 PERFORM pg_temp.f('s', 'delete from public.careers_retention_settings', 'permission denied');
 PERFORM pg_temp.f('p', 'insert into public.careers_retention_settings(id) values(true)', 'duplicate key');
 PERFORM pg_temp.f('p', 'delete from public.careers_retention_settings', 'append-only');
$t$);
SELECT pg_temp.test('25', $t$
 PERFORM pg_temp.app('a');
 PERFORM pg_temp.x('s', $q$insert into public.careers_erasure_log(candidate_id,scope,reason) values('{a_c}','full','data_request')$q$);
 PERFORM pg_temp.eq('aE', 'select count(*) from public.careers_erasure_log', '0');
 PERFORM pg_temp.c(pg_temp.v('aA', 'select count(*) from public.careers_erasure_log')::int >= 1, 'Admin cannot read the erasure ledger');
 PERFORM pg_temp.f('aA', $q$insert into public.careers_erasure_log(candidate_id,scope,reason) values('{a_c}','full','manual')$q$, 'permission denied');
 PERFORM pg_temp.f('s', 'delete from public.careers_erasure_log', 'permission denied');
 PERFORM pg_temp.f('p', 'delete from public.careers_erasure_log', 'append-only');
$t$);
SELECT pg_temp.test('26', $t$
 DECLARE t text; BEGIN
 PERFORM pg_temp.eq('p', $q$select count(*) from pg_class c where c.relnamespace='public'::regnamespace and c.relname = any(pg_temp.nt()) and c.relrowsecurity and c.relforcerowsecurity$q$, '15');
 PERFORM pg_temp.eq('p', $q$select count(*) from information_schema.role_table_grants where grantee in ('anon','PUBLIC') and table_name like 'careers_%'$q$, '0');
 PERFORM pg_temp.eq('p', $q$select count(*) from information_schema.column_privileges where grantee in ('anon','PUBLIC') and table_name like 'careers_%'$q$, '0');
 PERFORM pg_temp.eq('p', $q$select count(*) from pg_auth_members m join pg_roles r on r.oid=m.roleid where r.rolname like 'sync_careers%' and (m.set_option or m.inherit_option)$q$, '0');
 PERFORM pg_temp.eq('p', $q$select rolcanlogin::text||rolbypassrls::text||rolsuper::text from pg_roles where rolname='sync_careers_app_audit_writer'$q$, 'falsefalsefalse');
 PERFORM pg_temp.eq('p', $q$select has_schema_privilege('sync_careers_app_audit_writer','public','CREATE')::text$q$, 'false');
 PERFORM pg_temp.eq('p', $q$select string_agg(p.proname||':'||r.rolname,',' order by p.proname) from pg_proc p join pg_roles r on r.oid=p.proowner where p.prosecdef and p.pronamespace='public'::regnamespace$q$,
  'careers_app_audit:sync_careers_app_audit_writer,careers_public_jobs:sync_careers_public_reader,careers_role:sync_careers_role_reader,careers_sync_public_and_audit:sync_careers_audit_writer');
 FOREACH t IN ARRAY ARRAY['careers_candidates','careers_applications','careers_application_documents','careers_consents','careers_application_notes'] LOOP
  PERFORM pg_temp.eq('p', format($q$select has_table_privilege('sync_careers_app_audit_writer','public.%s','SELECT')::text$q$, t), 'false'); END LOOP; END;
 PERFORM pg_temp.eq('p', $q$select string_agg(table_name||':'||privilege_type, ',') from information_schema.role_table_grants where grantee='sync_careers_app_audit_writer'$q$, 'careers_application_events:INSERT');
 PERFORM pg_temp.eq('p', $q$select count(*) from pg_proc p where p.pronamespace='public'::regnamespace and proname like 'careers_%' and (proconfig is null or not 'search_path=pg_catalog' = any(proconfig))$q$, '0');
 PERFORM pg_temp.eq('p', $q$select count(*) from pg_proc p where p.pronamespace='public'::regnamespace and proname in ('careers_validate_application','careers_validate_candidate','careers_stamp_staff_row','careers_block_change','careers_guard_note','careers_app_audit','careers_apply_limit_hit','careers_apply_limits_purge','careers_actor','careers_guard_document','careers_guard_download_grant','careers_job_start','careers_job_finish') and (has_function_privilege('anon', p.oid, 'EXECUTE') or has_function_privilege('public', p.oid, 'EXECUTE'))$q$, '0');
$t$);
SELECT pg_temp.test('27', $t$
 DECLARE s text; BEGIN PERFORM pg_temp.app('a'); PERFORM pg_temp.doc('d', 'a', 1);
 PERFORM pg_temp.x('s', $q${U}scan_status='failed', scan_attempts=6 where id='{d}'$q$);
 PERFORM pg_temp.f('s', $q${U}scan_status='clean', scan_engine='clamav' where id='{d}'$q$, 'A scan verdict is final');
 PERFORM pg_temp.f('s', $q${U}{REL} where id='{d}'$q$, 'violates check constraint');
 PERFORM pg_temp.f('s', $q${U}backed_up_at=now() where id='{d}'$q$, 'violates check constraint');
 PERFORM pg_temp.x('s', $q${U}scan_status='pending' where id='{d}'$q$);
 PERFORM pg_temp.f('s', $q${U}scan_attempts=0 where id='{d}'$q$, 'Scan attempts cannot be reset');
 PERFORM pg_temp.f('s', $q${U}scan_attempts=13 where id='{d}'$q$, 'violates check constraint');
 PERFORM pg_temp.x('s', $q${U}scan_status='infected', scan_engine='clamav' where id='{d}'$q$);
 FOREACH s IN ARRAY ARRAY['clean','pending','failed'] LOOP PERFORM pg_temp.f('s', format($q${U}scan_status='%s' where id='{d}'$q$, s), 'A scan verdict is final'); END LOOP;
 PERFORM pg_temp.f('s', $q${U}sha256=repeat('e',64) where id='{d}'$q$, 'Document identity is permanent');
 PERFORM pg_temp.rel('b', 2);
 PERFORM pg_temp.f('s', $q${U}bucket='careers-cv-quarantine' where id='{b_d}'$q$, 'cannot return to quarantine');
 PERFORM pg_temp.f('s', $q${U}scan_status='pending' where id='{b_d}'$q$, 'A scan verdict is final');
 FOREACH s IN ARRAY ARRAY['aA','aE'] LOOP
  PERFORM pg_temp.f(s, $q${U}scan_status='clean' where id='{d}'$q$, 'permission denied');
  PERFORM pg_temp.f(s, 'select scan_last_error_code, backed_up_at from public.careers_application_documents', 'permission denied'); END LOOP; END;
$t$);
SELECT pg_temp.test('28', $t$
 PERFORM pg_temp.app('a'); PERFORM pg_temp.doc('d', 'a', 3);
 PERFORM pg_temp.f('s', $q${DI}) values('{a}','44444444-4444-4444-8444-444444444499/55555555-5555-4555-8555-555555555599','cv2.pdf','pdf',10,repeat('d',64))$q$, 'duplicate key');
$t$);
SELECT pg_temp.test('29', $t$
 DECLARE s text; ev text := $q$select string_agg(event_type||':'||actor_user_id, ',' order by event_type) from public.careers_application_events where application_id='{b}' and event_type like 'cv_download_%'$q$;
  ex text := $q$update public.careers_download_grants set expires_at=now()+interval '1 day' where id='{g}'$q$; BEGIN
 PERFORM pg_temp.app('a'); PERFORM pg_temp.doc('d', 'a', 4);
 PERFORM pg_temp.f('s', pg_temp.gq('d','a','A','1'), 'Only a clean, released document');
 PERFORM pg_temp.x('s', $q${U}scan_status='failed' where id='{d}'$q$);
 PERFORM pg_temp.f('s', pg_temp.gq('d','a','A','1'), 'Only a clean, released document');
 PERFORM pg_temp.x('s', $q${U}scan_status='pending' where id='{d}'$q$);
 PERFORM pg_temp.x('s', $q${U}scan_status='clean', scan_engine='clamav' where id='{d}'$q$);
 PERFORM pg_temp.f('s', pg_temp.gq('d','a','A','1'), 'Only a clean, released document');
 PERFORM pg_temp.x('s', $q${U}inspection_status='passed', inspection_engine='pdf-structure-v1' where id='{d}'$q$);
 PERFORM pg_temp.f('s', pg_temp.gq('d','a','A','1'), 'Only a clean, released document');
 PERFORM pg_temp.rel('b', 5);
 PERFORM pg_temp.f('s', pg_temp.gq('b_d','a','E','2'), 'Only a clean, released document');
 PERFORM pg_temp.f('s', pg_temp.gq('b_d','b','O','2'), 'active Careers staff only');
 PERFORM pg_temp.f('s', pg_temp.gq('b_d','b','E','2','10 minutes'), 'Invalid download grant lifetime');
 PERFORM pg_temp.f('aA', pg_temp.gq('b_d','b','A','3'), 'permission denied');
 PERFORM pg_temp.f('aE', pg_temp.gq('b_d','b','E','3'), 'permission denied');
 PERFORM pg_temp.f('n', 'select * from public.careers_download_grants', 'permission denied');
 PERFORM pg_temp.sv('g', 's', pg_temp.gq('b_d','b','E','2'));
 PERFORM pg_temp.f('aA', 'select token_sha256 from public.careers_download_grants', 'permission denied');
 FOREACH s IN ARRAY ARRAY['aE','aA'] LOOP PERFORM pg_temp.eq(s, $q$select count(*) from (select id from public.careers_download_grants where id='{g}') q$q$, '1'); END LOOP;
 PERFORM pg_temp.eq('aO', 'select count(*) from (select id from public.careers_download_grants) q', '0');
 PERFORM pg_temp.f('s', ex, 'permission denied'); PERFORM pg_temp.f('aE', ex, 'permission denied'); PERFORM pg_temp.f('pE', ex, 'cannot be altered');
 PERFORM pg_temp.f('s', $q$delete from public.careers_download_grants where id='{g}'$q$, 'permission denied');
 PERFORM pg_temp.eq('s', ev, 'cv_download_authorized:{E}');
 PERFORM pg_temp.eq('aE', pg_temp.use('g'), '{g}');
 PERFORM pg_temp.eq('s', ev, 'cv_download_authorized:{E},cv_download_started:{E}');
 PERFORM pg_temp.f('aE', pg_temp.use('g'), 'can be used once');
 PERFORM pg_temp.x('s', $q${U}deleted_at=now() where id='{b_d}'$q$);
 PERFORM pg_temp.f('s', pg_temp.gq('b_d','b','A','5'), 'Only a clean, released document'); END;
$t$);
SELECT pg_temp.test('30', $t$
 DECLARE r text; BEGIN
 PERFORM pg_temp.sv('run', 's', $q$select public.careers_job_start('email_retry','5 minutes')$q$);
 PERFORM pg_temp.c(pg_temp.sub('{run}') ~ '^[0-9a-f-]{36}$', 'no run id');
 PERFORM pg_temp.eq('s', $q$select public.careers_job_start('email_retry','5 minutes')$q$, '');
 PERFORM pg_temp.rx('s', $q$select public.careers_job_start('scan_retry','5 minutes')$q$, '^[0-9a-f-]{36}$');
 PERFORM pg_temp.eq('s', $q$select public.careers_job_finish('{run}',true,3,0,null)::text$q$, 'true');
 PERFORM pg_temp.eq('s', $q$select public.careers_job_finish('{run}',false,0,9,'late')::text$q$, 'false');
 PERFORM pg_temp.eq('s', $q$select status||processed from public.careers_job_runs where id='{run}'$q$, 'succeeded3');
 PERFORM pg_temp.sv('crashed', 's', $q$select public.careers_job_start('email_retry','5 minutes')$q$);
 PERFORM pg_temp.x('p', $q$update public.careers_job_runs set lock_expires_at=now()-interval '1 second' where id='{crashed}'$q$);
 PERFORM pg_temp.rx('s', $q$select public.careers_job_start('email_retry','5 minutes')$q$, '^[0-9a-f-]{36}$');
 PERFORM pg_temp.eq('s', $q$select status||':'||error_code from public.careers_job_runs where id='{crashed}'$q$, 'abandoned:lock_expired');
 PERFORM pg_temp.rx('s', $q$select public.careers_job_start('cv_backup','5 minutes')$q$, '^[0-9a-f-]{36}$');
 PERFORM pg_temp.eq('s', $q$select public.careers_job_start('cv_backup','5 minutes')$q$, '');
 PERFORM pg_temp.ne('20 parallel starts NOT EXECUTED: a rolled-back transaction is one session');
 PERFORM pg_temp.f('s', $q$select public.careers_job_start('anything_else','5 minutes')$q$, 'violates check constraint');
 PERFORM pg_temp.f('s', $q$select public.careers_job_start('email_retry','2 hours')$q$, 'Invalid maximum runtime');
 FOREACH r IN ARRAY ARRAY['n','aA'] LOOP
  PERFORM pg_temp.f(r, $q$select public.careers_job_start('email_retry','5 minutes')$q$, 'permission denied');
  PERFORM pg_temp.f(r, $q$select public.careers_job_finish('{run}',true,0,0,null)$q$, 'permission denied'); END LOOP; END;
 PERFORM pg_temp.c(pg_temp.v('aA', 'select count(*) from public.careers_job_runs') <> '0', 'Admin cannot see runs');
 PERFORM pg_temp.eq('aE', 'select count(*) from public.careers_job_runs', '0');
 PERFORM pg_temp.f('aA', $q$update public.careers_job_runs set status='succeeded'$q$, 'permission denied');
$t$);
SELECT pg_temp.test('31', $t$
 PERFORM pg_temp.app('a'); PERFORM pg_temp.x('s', $q$insert into public.careers_email_outbox(application_id,kind) values('{a}','team_notification')$q$);
 PERFORM pg_temp.x('s', $q$update public.careers_email_outbox set attempts=12, status='dead' where application_id='{a}'$q$);
 PERFORM pg_temp.f('s', $q$update public.careers_email_outbox set attempts=13 where application_id='{a}'$q$, 'violates check constraint');
$t$);
SELECT pg_temp.test('32', $t$
 PERFORM pg_temp.eq('p', 'select rolsuper::text from pg_roles where rolname=current_user', 'false');
 PERFORM pg_temp.c(pg_temp.v('p', $q$select count(*) from pg_default_acl d join pg_namespace n on n.oid=d.defaclnamespace where n.nspname='public' and defaclacl::text like '%anon=%'$q$)::int >= 1, 'no hosted default privileges found');
 PERFORM pg_temp.eq('p', $q$select count(*) from pg_class c where c.relnamespace='public'::regnamespace and c.relname = any(pg_temp.nt()) and has_any_column_privilege('anon', c.oid, 'SELECT,INSERT,UPDATE,REFERENCES')$q$, '0');
 PERFORM pg_temp.eq('p', $q$select count(*) from pg_class c where c.relnamespace='public'::regnamespace and c.relname = any(pg_temp.nt()) and has_table_privilege('anon', c.oid, 'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER')$q$, '0');
 PERFORM pg_temp.eq('p', $q$select count(*) from pg_class c where c.relnamespace='public'::regnamespace and c.relname in ('careers_apply_limits','careers_upload_intents') and has_table_privilege('authenticated', c.oid, 'SELECT,INSERT,UPDATE,DELETE,TRUNCATE')$q$, '0');
 PERFORM pg_temp.eq('p', $q$select count(*) from pg_class c where c.relnamespace='public'::regnamespace and c.relname = any(pg_temp.nt()) and has_table_privilege('authenticated', c.oid, 'DELETE,TRUNCATE')$q$, '0');
$t$);
