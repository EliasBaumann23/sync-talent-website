-- ===== ACCEPTANCE TESTS 33-42 (corrections from the independent review) =====
SELECT pg_temp.test('33', $t$
 DECLARE cv text[]; r text; BEGIN PERFORM pg_temp.app('a');
 FOREACH cv SLICE 1 IN ARRAY ARRAY[[',bucket,inspection_status,inspection_engine,inspected_at,scan_status,scan_engine,scanned_at,released_at', $q$,'careers-cv','passed','x',now(),'clean','x',now(),now()$q$],
  [',scan_status,scan_engine,scanned_at', $q$,'clean','x',now()$q$], [',inspection_status,inspection_engine,inspected_at', $q$,'passed','x',now()$q$], [',scan_status,scan_engine,scanned_at', $q$,'infected','x',now()$q$],
  [',scan_status', $q$,'failed'$q$], [',scan_attempts', ',3'], [',deleted_at', ',now()'], [',backed_up_at', ',now()'], [',scan_engine', $q$,'x'$q$]] LOOP
  FOREACH r IN ARRAY ARRAY['s','p'] LOOP
   PERFORM pg_temp.f(r, '{DI}'||cv[1]||$q$) values('{a}','66666666-6666-4666-8666-666666666601/77777777-7777-4777-8777-777777777701','cv.pdf','pdf',10,repeat('d',64)$q$||cv[2]||')', 'starts in quarantine with both checks pending');
  END LOOP; END LOOP; END;
 PERFORM pg_temp.eq('s', $q$select count(*) from public.careers_application_documents where application_id='{a}'$q$, '0');
$t$);
SELECT pg_temp.test('34', $t$
 DECLARE i text; s text; n int := 10; BEGIN
 FOREACH i IN ARRAY ARRAY['pending','passed','rejected'] LOOP FOREACH s IN ARRAY ARRAY['pending','clean','infected','failed'] LOOP
  PERFORM pg_temp.app('a'); PERFORM pg_temp.doc('d', 'a', n); n := n + 1;
  IF i <> 'pending' THEN PERFORM pg_temp.x('s', format($q${U}inspection_status='%s', inspection_engine='pdf-structure-v1' where id='{d}'$q$, i)); END IF;
  IF s <> 'pending' THEN PERFORM pg_temp.x('s', format($q${U}scan_status='%s'%s where id='{d}'$q$, s, CASE WHEN s <> 'failed' THEN $q$, scan_engine='clamav'$q$ ELSE '' END)); END IF;
  IF i = 'passed' AND s = 'clean' THEN PERFORM pg_temp.x('s', $q${U}{REL} where id='{d}'$q$); PERFORM pg_temp.c(true);
  ELSE PERFORM pg_temp.f('s', $q${U}{REL} where id='{d}'$q$, 'violates check constraint'); PERFORM pg_temp.f('p', $q${U}{REL} where id='{d}'$q$, 'violates check constraint'); END IF;
 END LOOP; END LOOP; END;
 PERFORM pg_temp.app('a'); PERFORM pg_temp.doc('d', 'a', 30);
 PERFORM pg_temp.x('s', $q${U}inspection_status='rejected', inspection_engine='pdf-structure-v1' where id='{d}'$q$);
 PERFORM pg_temp.f('s', $q${U}inspection_status='passed', scan_status='clean', scan_engine='clamav', {REL} where id='{d}'$q$, 'An inspection result is final');
 PERFORM pg_temp.f('s', $q${U}inspected_at=now()-interval '1 day' where id='{d}'$q$, 'An inspection result is final');
 PERFORM pg_temp.app('a'); PERFORM pg_temp.doc('d', 'a', 31);
 PERFORM pg_temp.x('s', $q${U}inspection_status='passed', inspection_engine='pdf-structure-v1', scan_status='clean', scan_engine='clamav', deleted_at=now() where id='{d}'$q$);
 PERFORM pg_temp.f('s', $q${U}{REL} where id='{d}'$q$, 'A deleted document cannot be released');
$t$);
SELECT pg_temp.test('35', $t$
 PERFORM pg_temp.rel('a', 40); PERFORM pg_temp.sv('g', 's', pg_temp.gq('a_d','a','L','a'));
 PERFORM pg_temp.x('p', $q$update public.careers_admin_users set active=false where user_id='{L}'$q$);
 PERFORM pg_temp.eq('aL', pg_temp.use('g'), '');
 PERFORM pg_temp.f('pL', pg_temp.use('g'), 'usable by active Careers staff only');
 PERFORM pg_temp.eq('s', $q$select (used_at is null)::text from public.careers_download_grants where id='{g}'$q$, 'true');
 PERFORM pg_temp.f('s', pg_temp.gq('a_d','a','L','b'), 'active Careers staff only');
 PERFORM pg_temp.x('p', $q$update public.careers_admin_users set active=true where user_id='{L}'$q$);
$t$);
SELECT pg_temp.test('36', $t$
 PERFORM pg_temp.rel('a', 41); PERFORM pg_temp.sv('g', 's', pg_temp.gq('a_d','a','E','c'));
 PERFORM pg_temp.x('s', $q${U}deleted_at=now() where id='{a_d}'$q$);
 PERFORM pg_temp.f('aE', pg_temp.use('g'), 'Only a clean, released document');
 PERFORM pg_temp.eq('s', $q$select (used_at is null)::text from public.careers_download_grants where id='{g}'$q$, 'true');
$t$);
SELECT pg_temp.test('37', $t$
 PERFORM pg_temp.rel('a', 42); PERFORM pg_temp.sv('g', 's', pg_temp.gq('a_d','a','E','d'));
 PERFORM pg_temp.eq('aA', pg_temp.use('g'), ''); PERFORM pg_temp.eq('aO', pg_temp.use('g'), '');
 PERFORM pg_temp.f('n', pg_temp.use('g'), 'permission denied');
 PERFORM pg_temp.f('s', pg_temp.use('g'), 'permission denied'); PERFORM pg_temp.f('sE', pg_temp.use('g'), 'permission denied');
 PERFORM pg_temp.f('pA', pg_temp.use('g'), 'only by the staff member it was issued to'); PERFORM pg_temp.f('p', pg_temp.use('g'), 'only by the staff member it was issued to');
 PERFORM pg_temp.eq('s', $q$select (used_at is null)::text from public.careers_download_grants where id='{g}'$q$, 'true');
 PERFORM pg_temp.eq('s', $q$select count(*) from public.careers_application_events where application_id='{a}' and event_type='cv_download_started'$q$, '0');
 PERFORM pg_temp.eq('aE', pg_temp.use('g'), '{g}');
$t$);
SELECT pg_temp.test('38', $t$
 PERFORM pg_temp.rel('a', 43); PERFORM pg_temp.sv('g', 's', pg_temp.gq('a_d','a','A','e'));
 PERFORM pg_temp.x('p', $q$alter table public.careers_download_grants disable trigger user; update public.careers_download_grants set expires_at=now()-interval '1 second' where id='{g}'; alter table public.careers_download_grants enable trigger user$q$);
 PERFORM pg_temp.f('aA', pg_temp.use('g'), 'has expired');
 PERFORM pg_temp.eq('s', $q$select (used_at is null)::text from public.careers_download_grants where id='{g}'$q$, 'true');
$t$);
SELECT pg_temp.test('39', $t$
 PERFORM pg_temp.ne('20 parallel uses of one grant NOT EXECUTED: a rolled-back transaction is one session and its rows are invisible to other sessions; single-session reuse is refused in test 29');
$t$);
SELECT pg_temp.test('40', $t$
 DECLARE e record; t text; BEGIN
 FOR e IN SELECT * FROM (VALUES ('careers_privacy_notices','SELECT'),('careers_retention_settings','SELECT'),('careers_data_requests','SELECT'),('careers_application_events','SELECT'),
  ('careers_candidates','INSERT,SELECT,UPDATE'),('careers_applications','INSERT,SELECT,UPDATE'),('careers_application_documents','INSERT,SELECT,UPDATE'),('careers_email_outbox','INSERT,SELECT,UPDATE'),
  ('careers_consents','INSERT,SELECT'),('careers_erasure_log','INSERT,SELECT'),('careers_download_grants','INSERT,SELECT'),('careers_application_notes','SELECT'),
  ('careers_apply_limits','DELETE,INSERT,SELECT,UPDATE'),('careers_upload_intents','DELETE,INSERT,SELECT,UPDATE'),('careers_job_runs','DELETE,INSERT,SELECT,UPDATE')) v(t, p) LOOP
  PERFORM pg_temp.eq('p', format($q$select coalesce(string_agg(privilege_type, ',' order by privilege_type),'') from information_schema.role_table_grants where table_schema='public' and table_name='%s' and grantee='service_role'$q$, e.t), e.p);
  PERFORM pg_temp.f('s', 'truncate public.'||e.t, 'permission denied'); PERFORM pg_temp.f('s', 'truncate public.'||e.t||' cascade', 'permission denied');
  PERFORM pg_temp.f('aA', 'truncate public.'||e.t, 'permission denied'); PERFORM pg_temp.f('n', 'truncate public.'||e.t, 'permission denied');
 END LOOP;
 PERFORM pg_temp.eq('p', $q$select string_agg(table_name||'.'||column_name||':'||privilege_type, ',' order by 1) from information_schema.column_privileges where table_schema='public' and grantee='service_role' and table_name='careers_application_notes' and privilege_type<>'SELECT'$q$, 'careers_application_notes.body:UPDATE');
 FOREACH t IN ARRAY ARRAY['careers_application_events','careers_consents','careers_privacy_notices','careers_erasure_log','careers_application_notes'] LOOP PERFORM pg_temp.f('p', 'truncate public.'||t||' cascade', 'append-only'); END LOOP; END;
 PERFORM pg_temp.app('a');
 PERFORM pg_temp.f('s', $q$insert into public.careers_application_events(application_id,event_type) values('{a}','forged')$q$, 'permission denied');
 PERFORM pg_temp.f('s', $q$update public.careers_application_events set detail='{}'$q$, 'permission denied');
 PERFORM pg_temp.f('s', 'delete from public.careers_application_events', 'permission denied');
 PERFORM pg_temp.f('s', $q$delete from public.careers_applications where id='{a}'$q$, 'permission denied');
 PERFORM pg_temp.f('s', 'delete from public.careers_candidates', 'permission denied');
 PERFORM pg_temp.f('s', 'delete from public.careers_application_documents', 'permission denied');
 PERFORM pg_temp.f('s', $q$update public.careers_data_requests set status='completed'$q$, 'permission denied');
 PERFORM pg_temp.f('s', 'update public.careers_retention_settings set recruitment_months=1', 'permission denied');
 PERFORM pg_temp.f('s', 'delete from public.careers_erasure_log', 'permission denied');
 PERFORM pg_temp.f('s', $q$update public.careers_erasure_log set reason='manual'$q$, 'permission denied');
$t$);
SELECT pg_temp.test('41', $t$
 PERFORM pg_temp.cand('ex', 'multi@example.invalid');
 PERFORM pg_temp.sv('a', 's', $q$insert into public.careers_applications(job_id,matched_candidate_id,match_status,submitted_first_name,submitted_email) values('{jo}','{ex}','suggested','Ana','multi@example.invalid') returning id$q$);
 PERFORM pg_temp.x('aA', $q$update public.careers_applications set candidate_id='{ex}', match_status='confirmed', status='in_review' where id='{a}'$q$);
 PERFORM pg_temp.eq('s', $q${EV} application_id='{a}' and event_type<>'submitted'$q$, 'match_confirmed,status_changed');
 PERFORM pg_temp.x('s', $q$update public.careers_applications set status='withdrawn', anonymized_at=now(), submitted_first_name=null, submitted_email=null where id='{a}'$q$);
 PERFORM pg_temp.eq('s', $q${EV} application_id='{a}' and event_type<>'submitted'$q$, 'anonymized,match_confirmed,status_changed,status_changed');
 PERFORM pg_temp.app('b'); PERFORM pg_temp.doc('d', 'b', 50);
 PERFORM pg_temp.x('s', $q${U}inspection_status='passed', inspection_engine='pdf-structure-v1', scan_status='clean', scan_engine='clamav', {REL} where id='{d}'$q$);
 PERFORM pg_temp.eq('s', $q${EV} application_id='{b}' and event_type like 'document_%'$q$, 'document_inspection_passed,document_received,document_released,document_scan_clean');
 PERFORM pg_temp.app('k'); PERFORM pg_temp.doc('d3', 'k', 51);
 PERFORM pg_temp.x('s', $q${U}inspection_status='rejected', inspection_engine='pdf-structure-v1', deleted_at=now() where id='{d3}'$q$);
 PERFORM pg_temp.eq('s', $q${EV} application_id='{k}' and event_type like 'document_%'$q$, 'document_deleted,document_inspection_rejected,document_received');
 PERFORM pg_temp.eq('s', $q$select detail->>'engine' from public.careers_application_events where application_id='{k}' and event_type='document_inspection_rejected'$q$, 'pdf-structure-v1');
 PERFORM pg_temp.cand('gone', 'gone@example.invalid'); PERFORM pg_temp.cand('tg', 'target@example.invalid');
 PERFORM pg_temp.x('s', $q$update public.careers_candidates set anonymized_at=now(), merged_into='{tg}', first_name=null, last_name=null, email=null, phone=null where id='{gone}'$q$);
 PERFORM pg_temp.eq('s', $q${EV} candidate_id='{gone}' and event_type<>'candidate_created'$q$, 'candidate_anonymized,candidate_merged,candidate_updated');
 PERFORM pg_temp.eq('s', $q$select (lower(string_agg(detail::text, ' ')) ~ 'example\.invalid|ana|ficticia|0000-0000')::text from public.careers_application_events where candidate_id='{gone}' or application_id in ('{a}','{b}','{k}')$q$, 'false');
$t$);
SELECT pg_temp.test('42', $t$
 DECLARE r text; red text := $q$update public.careers_application_notes set body='%s' where id='{n}'$q$; BEGIN PERFORM pg_temp.app('a');
 PERFORM pg_temp.sv('n', 'aE', $q$insert into public.careers_application_notes(application_id,body) values('{a}','Fictional private remark about Ana') returning id$q$);
 PERFORM pg_temp.f('s', format(red, '[redacted]'), 'append-only'); PERFORM pg_temp.f('s', format(red, 'rewritten by the backend'), 'append-only');
 PERFORM pg_temp.x('s', $q$update public.careers_applications set anonymized_at=now(), submitted_first_name=null, submitted_last_name=null, submitted_email=null where id='{a}'$q$);
 PERFORM pg_temp.f('s', format(red, '[redacted]'), 'append-only');
 PERFORM pg_temp.x('s', $q$insert into public.careers_erasure_log(application_id,scope,reason) values('{a}','documents_deleted','retention')$q$);
 PERFORM pg_temp.f('s', format(red, '[redacted]'), 'append-only');
 PERFORM pg_temp.x('s', $q$insert into public.careers_erasure_log(application_id,scope,reason) values('{a}','full','data_request')$q$);
 PERFORM pg_temp.f('s', format(red, 'rewritten by the backend'), 'append-only'); PERFORM pg_temp.f('s', format(red, ''), 'append-only');
 FOREACH r IN ARRAY ARRAY['aA','aE'] LOOP PERFORM pg_temp.f(r, format(red, '[redacted]'), 'permission denied'); END LOOP;
 PERFORM pg_temp.f('p', format(red, '[redacted]'), 'append-only');
 PERFORM pg_temp.f('s', $q$update public.careers_application_notes set body='[redacted]', author_user_id='{A}' where id='{n}'$q$, 'permission denied');
 PERFORM pg_temp.x('s', format(red, '[redacted]'));
 PERFORM pg_temp.eq('s', $q$select body||'|'||author_user_id from public.careers_application_notes where id='{n}'$q$, '[redacted]|{E}');
 PERFORM pg_temp.f('s', format(red, '[redacted]'), 'append-only'); END;
 PERFORM pg_temp.eq('s', $q${EV} application_id='{a}' and event_type like 'note_%'$q$, 'note_added,note_redacted');
 PERFORM pg_temp.eq('s', $q$select (lower(string_agg(detail::text, ' ')) like '%remark%')::text from public.careers_application_events where application_id='{a}'$q$, 'false');
 PERFORM pg_temp.app('b');
 PERFORM pg_temp.sv('n2', 'aA', $q$insert into public.careers_application_notes(application_id,body) values('{b}','Another fictional note') returning id$q$);
 PERFORM pg_temp.f('s', $q$update public.careers_application_notes set body='[redacted]' where id='{n2}'$q$, 'append-only');
$t$);
