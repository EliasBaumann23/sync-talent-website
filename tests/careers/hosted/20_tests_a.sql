-- ===== ACCEPTANCE TESTS 01-17 =====
SELECT pg_temp.test('01', $t$
 DECLARE t text; BEGIN FOREACH t IN ARRAY pg_temp.nt() LOOP
  PERFORM pg_temp.f('n', 'select * from public.'||t, 'permission denied');
  PERFORM pg_temp.f('n', 'delete from public.'||t, 'permission denied'); END LOOP; END;
 PERFORM pg_temp.f('n', $q$insert into public.careers_applications(job_id) values('{jo}')$q$, 'permission denied');
$t$);
SELECT pg_temp.test('02', $t$
 DECLARE r text; BEGIN FOREACH r IN ARRAY ARRAY['n','aA'] LOOP
  PERFORM pg_temp.f(r, $q$select public.careers_apply_limit_hit('ip:{H}','1 hour',5)$q$, 'permission denied');
  PERFORM pg_temp.f(r, 'select public.careers_apply_limits_purge()', 'permission denied'); END LOOP; END;
 PERFORM pg_temp.f('n', 'select public.careers_actor()', 'permission denied');
$t$);
SELECT pg_temp.test('03', $t$
 DECLARE t text; BEGIN PERFORM pg_temp.app('a');
 FOREACH t IN ARRAY ARRAY['careers_candidates','careers_applications','careers_consents','careers_application_notes','careers_application_events','careers_data_requests','careers_erasure_log','careers_privacy_notices','careers_retention_settings'] LOOP
  PERFORM pg_temp.eq('aO', 'select count(*) from public.'||t, '0'); END LOOP;
 PERFORM pg_temp.eq('aO', 'select count(*) from (select id from public.careers_application_documents) d', '0');
 FOREACH t IN ARRAY ARRAY['careers_apply_limits','careers_upload_intents'] LOOP PERFORM pg_temp.f('aO', 'select * from public.'||t, 'permission denied'); END LOOP;
 FOREACH t IN ARRAY ARRAY['careers_download_grants','careers_job_runs'] LOOP PERFORM pg_temp.eq('aO', 'select count(*) from (select id from public.'||t||') q', '0'); END LOOP; END;
 PERFORM pg_temp.f('aO', $q$insert into public.careers_application_notes(application_id,body) values('{a}','x')$q$, 'row-level security');
 PERFORM pg_temp.eq('aO', $q$update public.careers_applications set status='hired' where id='{a}' returning id$q$, '');
 PERFORM pg_temp.eq('s', $q$select status from public.careers_applications where id='{a}'$q$, 'new');
$t$);
SELECT pg_temp.test('04', $t$
 DECLARE r text; BEGIN FOREACH r IN ARRAY ARRAY['aA','aE'] LOOP
  PERFORM pg_temp.f(r, $q$insert into public.careers_applications(job_id) values('{jo}')$q$, 'permission denied');
  PERFORM pg_temp.f(r, $q$insert into public.careers_candidates(first_name) values('X')$q$, 'permission denied'); END LOOP; END;
$t$);
SELECT pg_temp.test('05', $t$
 PERFORM pg_temp.app('a', 'jo', 'Ana.Fictional@Example.invalid ', ',status,reference', $q$,'hired','FORGED'$q$);
 PERFORM pg_temp.rx('s', $q$select reference||'|'||status||'|'||submitted_email_normalized from public.careers_applications where id='{a}'$q$, '^APP-\d{4}-[0-9A-F]{10}\|new\|ana\.fictional@example\.invalid$');
 PERFORM pg_temp.eq('s', $q$select event_type from public.careers_application_events where application_id='{a}'$q$, 'submitted');
$t$);
SELECT pg_temp.test('06', $t$
 DECLARE j text; BEGIN PERFORM pg_temp.cand('c'); FOREACH j IN ARRAY ARRAY['jc','jd'] LOOP
  PERFORM pg_temp.f('s', format($q$insert into public.careers_applications(job_id,candidate_id) values('{%s}','{c}')$q$, j), 'not accepting applications'); END LOOP; END;
 PERFORM pg_temp.ne('expired vacancy NOT EXECUTED: an active vacancy with a past expiry arises only as time passes; inside one transaction it would need the existing careers_jobs triggers switched off, which this rehearsal does not do');
$t$);
SELECT pg_temp.test('07', $t$
 PERFORM pg_temp.app('a', 'jo', 'Ana.Fictional@Example.invalid ', ',idempotency_key', $q$,'11111111-1111-4111-8111-111111111111'$q$); PERFORM pg_temp.cand('c');
 PERFORM pg_temp.f('s', $q$insert into public.careers_applications(job_id,candidate_id,idempotency_key) values('{jo}','{c}','11111111-1111-4111-8111-111111111111')$q$, 'duplicate key');
$t$);
SELECT pg_temp.test('08', $t$
 DECLARE s text; q text := $q$update public.careers_applications set status='%s' where id='{a}'$q$; BEGIN PERFORM pg_temp.app('a');
 FOREACH s IN ARRAY ARRAY['in_review','shortlisted','interview','new'] LOOP PERFORM pg_temp.x('aE', format(q, s)); END LOOP;
 FOREACH s IN ARRAY ARRAY['rejected','hired','withdrawn'] LOOP PERFORM pg_temp.f('aE', format(q, s), 'Only Admin may set or reopen'); END LOOP;
 PERFORM pg_temp.x('aA', format(q, 'rejected'));
 PERFORM pg_temp.f('aE', format(q, 'in_review'), 'Only Admin may set or reopen');
 FOREACH s IN ARRAY ARRAY['in_review','hired','withdrawn'] LOOP PERFORM pg_temp.x('aA', format(q, s)); END LOOP;
 PERFORM pg_temp.f('aA', format(q, 'archived'), 'violates check constraint'); END;
 PERFORM pg_temp.eq('s', $q$select count(*) from public.careers_application_events where application_id='{a}' and event_type='status_changed'$q$, '8');
 PERFORM pg_temp.eq('s', $q$select count(distinct actor_user_id) from public.careers_application_events where application_id='{a}' and event_type='status_changed'$q$, '2');
$t$);
SELECT pg_temp.test('09', $t$
 DECLARE cv text[]; BEGIN PERFORM pg_temp.app('a');
 FOREACH cv SLICE 1 IN ARRAY ARRAY[['submitted_email',$q$'x@example.invalid'$q$],['reference',$q$'APP-X'$q$],['job_id',$q$'{jc}'$q$],['comments',$q$'x'$q$],['retention_until','now()'],['anonymized_at','now()']] LOOP
  PERFORM pg_temp.f('aA', format($q$update public.careers_applications set %s=%s where id='{a}'$q$, cv[1], cv[2]), 'permission denied'); END LOOP; END;
 PERFORM pg_temp.f('s', $q$update public.careers_applications set reference='APP-X' where id='{a}'$q$, 'permanent');
$t$);
SELECT pg_temp.test('10', $t$
 PERFORM pg_temp.app('a');
 PERFORM pg_temp.x('s', $q$update public.careers_applications set anonymized_at=now(), submitted_email=null, submitted_first_name=null, submitted_last_name=null where id='{a}'$q$);
 PERFORM pg_temp.f('aA', $q$update public.careers_applications set status='in_review' where id='{a}'$q$, 'Anonymized applications cannot be changed');
 PERFORM pg_temp.eq('s', $q$select count(*) from public.careers_application_events where application_id='{a}' and event_type='anonymized'$q$, '1');
$t$);
SELECT pg_temp.test('11', $t$
 PERFORM pg_temp.cand('ex', 'existing@example.invalid'); PERFORM pg_temp.cand('ot', 'other@example.invalid');
 PERFORM pg_temp.sv('before', 's', $q$select md5(row_to_json(c)::text) from public.careers_candidates c where id='{ex}'$q$);
 PERFORM pg_temp.sv('a', 's', $q$insert into public.careers_applications(job_id,matched_candidate_id,match_status,submitted_first_name,submitted_email) values('{jo}','{ex}','suggested','Impostor','existing@example.invalid') returning id$q$);
 PERFORM pg_temp.eq('s', $q$select md5(row_to_json(c)::text) from public.careers_candidates c where id='{ex}'$q$, '{before}');
 PERFORM pg_temp.f('s', $q$insert into public.careers_applications(job_id,candidate_id,matched_candidate_id,match_status) values('{jo}','{ex}','{ex}','suggested')$q$, 'violates check constraint');
 PERFORM pg_temp.f('aE', $q$update public.careers_applications set candidate_id='{ex}', match_status='confirmed' where id='{a}'$q$, 'Only Admin may confirm or reject');
 PERFORM pg_temp.f('aA', $q$update public.careers_applications set candidate_id='{ot}', match_status='confirmed' where id='{a}'$q$, 'must use the suggested candidate');
 PERFORM pg_temp.x('aA', $q$update public.careers_applications set candidate_id='{ex}', match_status='confirmed' where id='{a}'$q$);
 PERFORM pg_temp.eq('s', $q$select md5(row_to_json(c)::text) from public.careers_candidates c where id='{ex}'$q$, '{before}');
 PERFORM pg_temp.eq('s', $q$select count(*) from public.careers_application_events where application_id='{a}' and event_type='match_confirmed'$q$, '1');
 PERFORM pg_temp.f('aA', $q$update public.careers_applications set candidate_id='{ot}', match_status='confirmed' where id='{a}'$q$, 'Only a suggested match can be decided');
$t$);
SELECT pg_temp.test('12', $t$
 PERFORM pg_temp.cand('c', 'before@example.invalid');
 PERFORM pg_temp.eq('aE', $q$update public.careers_candidates set first_name='Hacked' where id='{c}' returning id$q$, '');
 PERFORM pg_temp.eq('s', $q$select first_name||'|'||identity_verified from public.careers_candidates where id='{c}'$q$, 'Ana|false');
 PERFORM pg_temp.x('aA', $q$update public.careers_candidates set email=' After@Example.invalid', identity_verified=true where id='{c}'$q$);
 PERFORM pg_temp.eq('s', $q$select email_normalized||'|'||phone_normalized from public.careers_candidates where id='{c}'$q$, 'after@example.invalid|525500000000');
 PERFORM pg_temp.eq('s', $q$select (detail::text like '%"email"%' and detail::text like '%identity_verified%' and lower(detail::text) not like '%example.invalid%')::text from public.careers_application_events where candidate_id='{c}' and event_type='candidate_updated'$q$, 'true');
 PERFORM pg_temp.f('aA', $q$update public.careers_candidates set source='manual' where id='{c}'$q$, 'permission denied');
 PERFORM pg_temp.f('aA', $q$delete from public.careers_candidates where id='{c}'$q$, 'permission denied');
$t$);
SELECT pg_temp.test('13', $t$
 PERFORM pg_temp.sv('c', 's', $q$insert into public.careers_candidates(first_name,identity_verified) values('Ana',true) returning id$q$);
 PERFORM pg_temp.eq('s', $q$select identity_verified||'|'||talent_pool||'|'||retention_class from public.careers_candidates where id='{c}'$q$, 'false|false|recruitment');
$t$);
SELECT pg_temp.test('14', $t$
 DECLARE r text; BEGIN PERFORM pg_temp.app('a');
 PERFORM pg_temp.sv('n', 'aE', $q$insert into public.careers_application_notes(application_id,body) values('{a}','Fictional note') returning id$q$);
 PERFORM pg_temp.eq('s', $q$select author_user_id from public.careers_application_notes where id='{n}'$q$, '{E}');
 PERFORM pg_temp.f('aE', $q$insert into public.careers_application_notes(application_id,body,author_user_id) values('{a}','x','{A}')$q$, 'permission denied');
 PERFORM pg_temp.f('aE', $q$insert into public.careers_application_notes(application_id,body) values('{a}','   ')$q$, 'violates check constraint');
 FOREACH r IN ARRAY ARRAY['aA','aE'] LOOP
  PERFORM pg_temp.f(r, $q$update public.careers_application_notes set body='x' where id='{n}'$q$, 'permission denied');
  PERFORM pg_temp.f(r, $q$delete from public.careers_application_notes where id='{n}'$q$, 'permission denied'); END LOOP; END;
 PERFORM pg_temp.f('s', $q$delete from public.careers_application_notes where id='{n}'$q$, 'permission denied');
 PERFORM pg_temp.f('s', $q$update public.careers_application_notes set author_user_id='{A}' where id='{n}'$q$, 'permission denied');
 PERFORM pg_temp.f('p', $q$delete from public.careers_application_notes where id='{n}'$q$, 'append-only');
 PERFORM pg_temp.f('p', $q$update public.careers_application_notes set author_user_id='{A}' where id='{n}'$q$, 'append-only');
 PERFORM pg_temp.eq('s', $q$select count(*) from public.careers_application_events where application_id='{a}' and event_type='note_added'$q$, '1');
$t$);
SELECT pg_temp.test('15', $t$
 DECLARE r text; BEGIN PERFORM pg_temp.app('a'); FOREACH r IN ARRAY ARRAY['aA','aE'] LOOP
  PERFORM pg_temp.f(r, $q$insert into public.careers_application_events(application_id,event_type) values('{a}','forged')$q$, 'permission denied');
  PERFORM pg_temp.f(r, $q$update public.careers_application_events set event_type='x'$q$, 'permission denied');
  PERFORM pg_temp.f(r, 'delete from public.careers_application_events', 'permission denied'); END LOOP; END;
 PERFORM pg_temp.f('s', $q$update public.careers_application_events set event_type='x' where application_id='{a}'$q$, 'permission denied');
 PERFORM pg_temp.f('s', $q$delete from public.careers_application_events where application_id='{a}'$q$, 'permission denied');
 PERFORM pg_temp.f('p', $q$update public.careers_application_events set event_type='x' where application_id='{a}'$q$, 'append-only');
 PERFORM pg_temp.f('p', $q$delete from public.careers_application_events where application_id='{a}'$q$, 'append-only');
$t$);
SELECT pg_temp.test('16', $t$
 DECLARE row text := $q$insert into public.careers_consents(application_id,candidate_id,purpose,action,notice_id,language,provenance) values('{a}','{a_c}','talent_pool','%s','{N}','en','staff_recorded')$q$; BEGIN
 PERFORM pg_temp.app('a');
 PERFORM pg_temp.x('s', $q$insert into public.careers_consents(application_id,candidate_id,purpose,action,notice_id,language) values('{a}','{a_c}','recruitment','granted','{N}','en'),('{a}','{a_c}','talent_pool','declined','{N}','en')$q$);
 PERFORM pg_temp.eq('s', $q$select talent_pool::text from public.careers_candidates where id='{a_c}'$q$, 'false');
 PERFORM pg_temp.f('aA', format(row, 'granted'), 'row-level security');
 PERFORM pg_temp.f('aE', format(row, 'withdrawn'), 'row-level security');
 PERFORM pg_temp.sv('cid', 'aA', format(row, 'withdrawn')||' returning id'); END;
 PERFORM pg_temp.eq('s', $q$select recorded_by from public.careers_consents where id='{cid}'$q$, '{A}');
 PERFORM pg_temp.f('s', $q$update public.careers_consents set action='granted' where id='{cid}'$q$, 'permission denied');
 PERFORM pg_temp.f('s', $q$delete from public.careers_consents where id='{cid}'$q$, 'permission denied');
 PERFORM pg_temp.f('p', $q$update public.careers_consents set action='granted' where id='{cid}'$q$, 'append-only');
 PERFORM pg_temp.f('p', $q$delete from public.careers_consents where id='{cid}'$q$, 'append-only');
 PERFORM pg_temp.f('s', $q$insert into public.careers_consents(application_id,purpose,action,notice_id,language) values('{a}','recruitment','granted','00000000-0000-0000-0000-000000000000','en')$q$, 'foreign key');
 PERFORM pg_temp.eq('s', $q$select count(*) from public.careers_application_events where application_id='{a}' and event_type like 'consent_%'$q$, '3');
$t$);
SELECT pg_temp.test('17', $t$
 DECLARE ins text := $q$insert into public.careers_privacy_notices(version,language,effective_from,content_sha256,public_url) values('%s','es',now(),repeat('c',64),'https://example.com/aviso')$q$; BEGIN
 PERFORM pg_temp.f('aE', format(ins, 'v-ed'), 'row-level security');
 PERFORM pg_temp.x('aA', format(ins, 'v-ad'));
 PERFORM pg_temp.f('aA', format(ins, 'v-ad'), 'duplicate key'); END;
 PERFORM pg_temp.f('aA', $q$update public.careers_privacy_notices set version='x'$q$, 'permission denied');
 PERFORM pg_temp.f('s', $q$update public.careers_privacy_notices set version='x'$q$, 'permission denied');
 PERFORM pg_temp.f('p', $q$update public.careers_privacy_notices set version='x'$q$, 'append-only');
$t$);
