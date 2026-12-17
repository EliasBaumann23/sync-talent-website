-- ===== MIGRATION B WITH NATIVE APPLICATIONS SWITCHED ON (simulated), THEN SWITCHED OFF AGAIN =====
SELECT pg_temp.test('B16', $t$  -- publishing a native vacancy once native applications are on: Admin only, no address published
 DECLARE j jsonb; BEGIN
 PERFORM pg_temp.eq('aA', 'select public.careers_native_applications_enabled()::text', 'true');
 PERFORM pg_temp.f('aE', $q$update public.careers_jobs set status='active' where slug='rehearsal-nat'$q$, 'Editors can only manage Draft content');
 PERFORM pg_temp.eq('aO', $q$with u as (update public.careers_jobs set status='active' where slug='rehearsal-nat' returning 1) select count(*) from u$q$, '0');
 PERFORM pg_temp.c(jsonb_array_length(pg_temp.feed('nat')) = 0, 'native vacancy public before an Admin published it');
 PERFORM pg_temp.x('aA', $q$update public.careers_jobs set status='active' where slug='rehearsal-nat'$q$);
 j := pg_temp.feed('nat');
 PERFORM pg_temp.c(jsonb_array_length(j) = 1 AND j->0->>'application_method' = 'native' AND j->0->'application_url' = 'null'::jsonb AND j->0->>'published_at' IS NOT NULL, 'feed '||left(j::text,120));
 PERFORM pg_temp.eq('p', $q$select string_agg(event_type, ',' order by created_at, event_type) from public.careers_job_events where job_id='{jn}' and event_type='published'$q$, 'published');
 PERFORM pg_temp.f('aA', $q$update public.careers_jobs set application_url='https://example.com/apply' where slug='rehearsal-nat'$q$, 'A native vacancy cannot carry an external application URL');
 END;
$t$);
SELECT pg_temp.test('B17', $t$  -- web applications: native, active vacancies only
 DECLARE j text; BEGIN PERFORM pg_temp.cand('c');
 PERFORM pg_temp.app('b17', 'jn');
 PERFORM pg_temp.eq('p', $q$select source||' '||status from public.careers_applications where id='{b17}'$q$, 'web_form new');
 PERFORM pg_temp.c(pg_temp.bj('aA', 'nat-hold', 'native', '') = '', 'native draft'); PERFORM pg_temp.sv('jnh', 'p', $q$select id from public.careers_jobs where slug='rehearsal-nat-hold'$q$);
 PERFORM pg_temp.f('s', $q$insert into public.careers_applications(job_id,candidate_id) values('{jnh}','{c}')$q$, 'not accepting applications');
 PERFORM pg_temp.x('aA', $q$update public.careers_jobs set status='active' where slug='rehearsal-nat-hold'$q$);
 PERFORM pg_temp.x('aA', $q$update public.careers_jobs set status='on_hold' where slug='rehearsal-nat-hold'$q$);
 PERFORM pg_temp.sv('jsw', 'p', $q$select id from public.careers_jobs where slug='rehearsal-sw'$q$);
 FOREACH j IN ARRAY ARRAY['jx','jsw','jnh','jc','jd'] LOOP  -- external active (two), native paused, native closed, native draft
  PERFORM pg_temp.f('s', format($q$insert into public.careers_applications(job_id,candidate_id) values('{%s}','{c}')$q$, j), 'not accepting applications'); END LOOP;
 PERFORM pg_temp.ne('expired native vacancy NOT EXECUTED: same reason as test 06 (an active vacancy with a past expiry arises only as time passes; existing triggers are not switched off)');
 END;
$t$);
SELECT pg_temp.test('B18', $t$  -- switching the method of a published vacancy
 PERFORM pg_temp.cand('c');
 PERFORM pg_temp.f('aA', $q$update public.careers_jobs set application_method='external' where slug='rehearsal-nat'$q$, 'A valid HTTPS application URL is required');
 PERFORM pg_temp.x('aA', $q$update public.careers_jobs set application_method='external', application_url='https://example.com/apply/nat' where slug='rehearsal-nat'$q$);
 PERFORM pg_temp.c(pg_temp.feed('nat')->0->>'application_method' = 'external' AND pg_temp.feed('nat')->0->>'application_url' = 'https://example.com/apply/nat', 'feed after switching to external');
 PERFORM pg_temp.f('s', $q$insert into public.careers_applications(job_id,candidate_id) values('{jn}','{c}')$q$, 'not accepting applications');
 PERFORM pg_temp.eq('aA', $q$select count(*) from public.careers_applications where job_id='{jn}'$q$, '1');   -- the earlier application is kept and readable
 PERFORM pg_temp.f('aA', $q$update public.careers_jobs set application_method='native' where slug='rehearsal-nat'$q$, 'A native vacancy cannot carry an external application URL');
 PERFORM pg_temp.x('aA', $q$update public.careers_jobs set application_method='native', application_url=null where slug='rehearsal-nat'$q$);
 PERFORM pg_temp.c(pg_temp.feed('nat')->0->>'application_method' = 'native' AND pg_temp.feed('nat')->0->'application_url' = 'null'::jsonb, 'feed after switching back to native');
 PERFORM pg_temp.x('s', $q$insert into public.careers_applications(job_id,candidate_id) values('{jn}','{c}')$q$);
 PERFORM pg_temp.eq('p', $q$select string_agg(event_type, ',' order by event_type) from public.careers_job_events where job_id='{jn}'$q$, 'created,paused,published,returned_to_draft,updated,updated');
$t$);
SELECT pg_temp.test('B19', $t$  -- switching native applications off again closes the door without removing anything
 PERFORM pg_temp.cand('c'); PERFORM pg_temp.sw(false);
 PERFORM pg_temp.f('s', $q$insert into public.careers_applications(job_id,candidate_id) values('{jn}','{c}')$q$, 'not accepting applications');
 PERFORM pg_temp.f('s', $q$insert into public.careers_applications(job_id,candidate_id) values('{jo}','{c}')$q$, 'not accepting applications');
 PERFORM pg_temp.c(jsonb_array_length(pg_temp.feed('nat')) = 1, 'published native vacancy disappeared');
 PERFORM pg_temp.f('aA', $q$update public.careers_jobs set summary='Changed while off' where slug='rehearsal-nat'$q$, 'Native applications are not available yet');
 PERFORM pg_temp.x('aA', $q$update public.careers_jobs set status='on_hold' where slug='rehearsal-nat'$q$);
 PERFORM pg_temp.c(jsonb_array_length(pg_temp.feed('nat')) = 0, 'paused native vacancy still public');
 PERFORM pg_temp.f('aA', $q$update public.careers_jobs set status='active' where slug='rehearsal-nat'$q$, 'Native applications are not available yet');
 PERFORM pg_temp.x('aA', $q$update public.careers_jobs set status='closed' where id='{jo}'$q$);
 PERFORM pg_temp.eq('aA', $q$select count(*) from public.careers_applications where job_id='{jn}'$q$, '2');
 PERFORM pg_temp.x('aA', $q$update public.careers_jobs set summary='External vacancies are unaffected' where slug='rehearsal-lg-active'$q$);
 PERFORM pg_temp.c(jsonb_array_length(pg_temp.feed('lg-active')) = 1, 'external vacancy affected by the switch');
$t$);
SELECT pg_temp.test('B20', $t$  -- final state inside the transaction
 PERFORM pg_temp.c(pg_temp.sub('{fp0}') = pg_temp.sub('{fpre}'), 'objects at the start of the transaction differ from the read-only fingerprint taken before the rehearsal: '||pg_temp.sub('{fp0}'));
 PERFORM pg_temp.c(pg_temp.fp() = pg_temp.sub('{fp1}'), 'structure after all tests differs from the structure immediately after the migration: '||pg_temp.fp());
 PERFORM pg_temp.eq('p', $q$select count(*) from public.careers_jobs where slug not like 'rehearsal-%' and application_method <> 'external'$q$, '0');
 PERFORM pg_temp.info('FINGERPRINT AFTER MIGRATION B (compare with the permanent installation): '||pg_temp.fp()||'; pre-rehearsal read-only value '||pg_temp.sub('{fpre}')||'; at start '||pg_temp.sub('{fp0}'));
 PERFORM pg_temp.info('ran as '||current_user||' (session '||session_user||', superuser '||(SELECT rolsuper FROM pg_roles WHERE rolname=current_user)||', bypassrls '||(SELECT rolbypassrls FROM pg_roles WHERE rolname=current_user)||'), PostgreSQL '||current_setting('server_version'));
$t$);
