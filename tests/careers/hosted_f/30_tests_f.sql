SELECT pg_temp.test('F00', $t$  -- structure: two functions and one trigger added; nothing changed or removed; records untouched
 PERFORM pg_temp.c((SELECT v FROM ids WHERE k='fp0') = (SELECT v FROM ids WHERE k='fpre'), 'fingerprint before');
 PERFORM pg_temp.eq('p', $q$select count(*) from (select x from fp_pre except select x from pg_temp.fpl() x) q$q$, '0');
 PERFORM pg_temp.eq('p', $q$select count(*)||' '||string_agg(left(x,1), '' order by left(x,1)) from (select x from pg_temp.fpl() x except select x from fp_pre) q$q$, '3 ffg');
 PERFORM pg_temp.eq('p', $q$select string_agg(proname||':'||pg_get_userbyid(proowner)||':'||prosecdef||':'||provolatile::text||':'||proconfig::text||':'||coalesce(proacl::text,''), ' ; ' order by proname) from pg_proc where pronamespace='public'::regnamespace and proname in ('careers_export_snapshot','careers_guard_acceptance_window')$q$,
  (SELECT 'careers_export_snapshot:'||current_user||':false:s:{search_path=pg_catalog}:{'||current_user||'=X/'||current_user||',service_role=X/'||current_user||'} ; careers_guard_acceptance_window:'||current_user||':false:v:{search_path=pg_catalog}:{'||current_user||'=X/'||current_user||',service_role=X/'||current_user||'}'));
 PERFORM pg_temp.eq('p', $q$select string_agg(tgname, ',' order by tgname) from pg_trigger where tgrelid='public.careers_jobs'::regclass and not tgisinternal and tgenabled='O'$q$, 'careers_guard_acceptance_job,careers_guard_acceptance_window,careers_sync_public_and_audit,careers_validate_job');
 PERFORM pg_temp.c((SELECT count(*)||' '||md5(coalesce(string_agg(to_jsonb(j)::text, '|' ORDER BY j.id), '')) FROM public.careers_jobs j) = (SELECT v FROM ids WHERE k='jobs0'), 'vacancies changed by the migration');
 PERFORM pg_temp.c((SELECT count(*)||' '||md5(coalesce(string_agg(to_jsonb(e)::text, '|' ORDER BY e.id), '')) FROM public.careers_job_events e) = (SELECT v FROM ids WHERE k='ev0'), 'vacancy history changed by the migration');
 PERFORM pg_temp.c((SELECT count(*)||' '||md5(coalesce(string_agg(to_jsonb(p)::text, '|' ORDER BY p.slug), '')) FROM public.careers_public_positions p) = (SELECT v FROM ids WHERE k='pub0'), 'public list changed by the migration');
 PERFORM pg_temp.eq('p', 'select public.careers_native_applications_enabled()::text', 'false');
$t$);
SELECT pg_temp.test('F01', $t$  -- snapshot: the backend only; not a visitor, not a signed-in session; it adds no table permission
 PERFORM pg_temp.f('n', 'select public.careers_export_snapshot()', 'permission denied');
 PERFORM pg_temp.sv('nobody', 'p', 'select gen_random_uuid()');
 PERFORM pg_temp.f('anobody', 'select public.careers_export_snapshot()', 'permission denied');
 PERFORM pg_temp.eq('s', $q$select public.careers_export_snapshot()->>'format'$q$, 'sync-careers-export/2');
 PERFORM pg_temp.eq('s', $q$select count(*) from jsonb_object_keys(public.careers_export_snapshot()->'tables')$q$, '16');
 PERFORM pg_temp.eq('p', $q$select count(*) from information_schema.role_table_grants where grantee in ('anon','authenticated','service_role') and table_schema='public' and table_name like 'careers\_%'$q$, (SELECT v FROM ids WHERE k='grants0'));
$t$);
SELECT pg_temp.test('F02', $t$  -- snapshot: complete and equal to the tables, row for row, including a record written in this transaction
 PERFORM pg_temp.x('s', pg_temp.job('rehearsal-f-ext', 'external'));
 PERFORM pg_temp.eq('s', $q$select string_agg(k||'='||jsonb_array_length(v), ',' order by k) from jsonb_each(public.careers_export_snapshot()->'tables') e(k,v) where k in ('careers_jobs','careers_job_events','careers_admin_users','careers_clients','careers_applications','careers_erasure_log')$q$,
  (SELECT 'careers_admin_users='||(SELECT count(*) FROM public.careers_admin_users)||',careers_applications='||(SELECT count(*) FROM public.careers_applications)||',careers_clients='||(SELECT count(*) FROM public.careers_clients)||',careers_erasure_log='||(SELECT count(*) FROM public.careers_erasure_log)||',careers_job_events='||(SELECT count(*) FROM public.careers_job_events)||',careers_jobs='||(SELECT count(*) FROM public.careers_jobs)));
 PERFORM pg_temp.eq('s', $q$select md5((public.careers_export_snapshot()->'tables'->'careers_jobs')::text) = md5((select jsonb_agg(to_jsonb(j) order by j.id) from public.careers_jobs j)::text)$q$, 'true');
 PERFORM pg_temp.eq('s', $q$select (public.careers_export_snapshot()->>'snapshot') ~ '^[0-9]+:[0-9]+:'$q$, 'true');
$t$);
SELECT pg_temp.test('F03', $t$  -- regression: an ordinary vacancy is published, paused and republished exactly as before
 PERFORM pg_temp.x('s', pg_temp.act('rehearsal-f-ext'));
 PERFORM pg_temp.eq('n', pg_temp.one('rehearsal-f-ext'), '1');
 PERFORM pg_temp.x('s', $q$update public.careers_jobs set status='on_hold' where slug='rehearsal-f-ext'$q$);
 PERFORM pg_temp.x('s', pg_temp.act('rehearsal-f-ext'));
 PERFORM pg_temp.eq('p', $q$select string_agg(event_type, ',' order by event_type) from public.careers_job_events where job_id=(select id from public.careers_jobs where slug='rehearsal-f-ext')$q$, 'created,paused,published,reactivated');
 PERFORM pg_temp.x('s', pg_temp.job('rehearsal-f-real', 'native'));
 PERFORM pg_temp.f('s', pg_temp.act('rehearsal-f-real'), 'Native applications are not available yet');
$t$);
SELECT pg_temp.switch('true');
SELECT pg_temp.test('F04', $t$  -- acceptance window (switch on for this rehearsal only): while a fictional vacancy is active, no real native vacancy can become active
 PERFORM pg_temp.x('s', pg_temp.job('acceptance-test-rehearsal', 'native'));
 PERFORM pg_temp.x('s', pg_temp.act('acceptance-test-rehearsal'));
 PERFORM pg_temp.f('s', pg_temp.act('rehearsal-f-real'), 'while an acceptance-test vacancy is active');
 PERFORM pg_temp.f('s', pg_temp.job('rehearsal-f-direct', 'native', ',status', $x$,'active'$x$), '');
 PERFORM pg_temp.f('s', $q$update public.careers_jobs set application_method='native', application_url=null where slug='rehearsal-f-ext'$q$, '');
 PERFORM pg_temp.eq('p', $q$select count(*) from public.careers_jobs where status='active' and application_method='native' and left(slug,16) <> 'acceptance-test-'$q$, '0');
 PERFORM pg_temp.x('s', $q$update public.careers_jobs set summary='edited during the window' where slug='rehearsal-f-ext'$q$);
 PERFORM pg_temp.x('s', $q$update public.careers_jobs set summary='edited' where slug='acceptance-test-rehearsal'$q$);
 PERFORM pg_temp.eq('n', pg_temp.feed('acceptance-test-%'), '0');
$t$);
SELECT pg_temp.test('F05', $t$  -- after the window: a real native vacancy can be active again, and then no fictional vacancy can
 PERFORM pg_temp.x('s', $q$update public.careers_jobs set status='closed' where slug='acceptance-test-rehearsal'$q$);
 PERFORM pg_temp.x('s', pg_temp.act('rehearsal-f-real'));
 PERFORM pg_temp.x('s', pg_temp.job('acceptance-test-second', 'native'));
 PERFORM pg_temp.f('s', pg_temp.act('acceptance-test-second'), 'while a real native vacancy is active');
 PERFORM pg_temp.x('s', $q$update public.careers_jobs set status='on_hold' where slug='rehearsal-f-real'$q$);
 PERFORM pg_temp.x('s', pg_temp.act('acceptance-test-second'));
 PERFORM pg_temp.f('s', pg_temp.act('rehearsal-f-real'), 'while an acceptance-test vacancy is active');
 PERFORM pg_temp.x('s', $q$update public.careers_jobs set status='closed' where slug in ('acceptance-test-second','rehearsal-f-real')$q$);
$t$);
SELECT pg_temp.switch('false');
SELECT pg_temp.test('F06', $t$  -- after the tests: the switch is off with its original text; the structure equals the state right after the migration
 PERFORM pg_temp.eq('p', 'select public.careers_native_applications_enabled()::text', 'false');
 PERFORM pg_temp.c(pg_temp.fp() = (SELECT v FROM ids WHERE k='fp1'), 'fingerprint after the tests differs from the fingerprint after the migration: '||pg_temp.fp());
 PERFORM pg_temp.c((SELECT concat_ws(',', (SELECT count(*) FROM public.careers_applications), (SELECT count(*) FROM public.careers_candidates), (SELECT count(*) FROM public.careers_application_documents)) ) = (SELECT substring(v from '^[0-9]+,[0-9]+,[0-9]+') FROM ids WHERE k='cnt0'), 'candidate records changed');
$t$);
