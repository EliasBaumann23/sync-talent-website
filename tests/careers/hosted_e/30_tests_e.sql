SELECT pg_temp.test('E00', $t$  -- structure: one function body changed, one function, one trigger and one constraint added; nothing else
 PERFORM pg_temp.c((SELECT v FROM ids WHERE k='fp0') = (SELECT v FROM ids WHERE k='fpre'), 'fingerprint before');
 PERFORM pg_temp.eq('p', $q$select count(*)||' '||count(*) filter (where x ~ '^f public\.careers_sync_public_and_audit\(\)') from (select x from fp_pre except select x from pg_temp.fpl() x) q$q$, '1 1');
 PERFORM pg_temp.eq('p', $q$select count(*)||' '||string_agg(left(x,1), '' order by left(x,1)) from (select x from pg_temp.fpl() x except select x from fp_pre) q$q$, '4 ffgk');
 PERFORM pg_temp.eq('p', $q$select string_agg(proname||':'||pg_get_userbyid(proowner)||':'||prosecdef||':'||proconfig::text||':'||coalesce(proacl::text,''), ' ; ' order by proname) from pg_proc where pronamespace='public'::regnamespace and proname in ('careers_sync_public_and_audit','careers_guard_acceptance_job')$q$,
  (SELECT 'careers_guard_acceptance_job:'||current_user||':false:{search_path=pg_catalog}:{'||current_user||'=X/'||current_user||',service_role=X/'||current_user||'} ; careers_sync_public_and_audit:sync_careers_audit_writer:true:{search_path=pg_catalog}:'||(SELECT substring(x from 'acl=(\S*)') FROM fp_pre WHERE x ~ '^f public\.careers_sync_public_and_audit')));
 PERFORM pg_temp.eq('p', $q$select count(*) from pg_auth_members m where m.roleid='sync_careers_audit_writer'::regrole and (m.inherit_option or m.set_option)$q$, '0');
 PERFORM pg_temp.c((SELECT count(*)||' '||md5(coalesce(string_agg(to_jsonb(j)::text, '|' ORDER BY j.id), '')) FROM public.careers_jobs j) = (SELECT v FROM ids WHERE k='jobs0'), 'vacancies changed by the migration');
 PERFORM pg_temp.c((SELECT count(*)||' '||md5(coalesce(string_agg(to_jsonb(e)::text, '|' ORDER BY e.id), '')) FROM public.careers_job_events e) = (SELECT v FROM ids WHERE k='ev0'), 'vacancy history changed by the migration');
 PERFORM pg_temp.c((SELECT count(*)||' '||md5(coalesce(string_agg(to_jsonb(p)::text, '|' ORDER BY p.slug), '')) FROM public.careers_public_positions p) = (SELECT v FROM ids WHERE k='pub0'), 'public list changed by the migration');
 PERFORM pg_temp.eq('p', 'select public.careers_native_applications_enabled()::text', 'false');
$t$);
SELECT pg_temp.test('E01', $t$  -- regression: an ordinary vacancy is published, updated, paused and republished exactly as before
 PERFORM pg_temp.x('s', pg_temp.job('rehearsal-e-ext', 'external'));
 PERFORM pg_temp.eq('n', pg_temp.one('rehearsal-e-ext'), '0');
 PERFORM pg_temp.x('s', pg_temp.act('rehearsal-e-ext'));
 PERFORM pg_temp.eq('n', pg_temp.one('rehearsal-e-ext'), '1');
 PERFORM pg_temp.eq('n', pg_temp.feed('rehearsal-e-%'), '1');
 PERFORM pg_temp.x('s', $q$update public.careers_jobs set summary='changed' where slug='rehearsal-e-ext'$q$);
 PERFORM pg_temp.eq('n', $q$select public.careers_public_jobs('rehearsal-e-ext',0,100)->0->>'summary'$q$, 'changed');
 PERFORM pg_temp.x('s', $q$update public.careers_jobs set status='on_hold' where slug='rehearsal-e-ext'$q$);
 PERFORM pg_temp.eq('n', pg_temp.one('rehearsal-e-ext'), '0');
 PERFORM pg_temp.x('s', pg_temp.act('rehearsal-e-ext'));
 PERFORM pg_temp.eq('n', pg_temp.one('rehearsal-e-ext'), '1');
 PERFORM pg_temp.eq('p', $q$select string_agg(event_type, ',' order by event_type) from public.careers_job_events where job_id=(select id from public.careers_jobs where slug='rehearsal-e-ext')$q$, 'created,paused,published,reactivated,updated');
$t$);
SELECT pg_temp.test('E02', $t$  -- an acceptance-test vacancy can exist, but cannot be active while native applications are off
 PERFORM pg_temp.x('s', pg_temp.job('acceptance-test-rehearsal', 'native'));
 PERFORM pg_temp.f('s', pg_temp.act('acceptance-test-rehearsal'), 'Native applications are not available yet');
 PERFORM pg_temp.eq('p', $q$select count(*) from public.careers_public_positions where slug like 'acceptance-test-%'$q$, '0');
$t$);
SELECT pg_temp.switch('true');
SELECT pg_temp.test('E03', $t$  -- active acceptance-test vacancy (switch on for this rehearsal only): never in the public list, by list, by direct request, or stored
 PERFORM pg_temp.eq('p', 'select public.careers_native_applications_enabled()::text', 'true');
 PERFORM pg_temp.x('s', pg_temp.act('acceptance-test-rehearsal'));
 PERFORM pg_temp.eq('p', $q$select status||':'||(published_at is not null) from public.careers_jobs where slug='acceptance-test-rehearsal'$q$, 'active:true');
 PERFORM pg_temp.eq('p', $q$select count(*) from public.careers_public_positions where slug like 'acceptance-test-%'$q$, '0');
 PERFORM pg_temp.eq('n', pg_temp.one('acceptance-test-rehearsal'), '0');
 PERFORM pg_temp.eq('n', pg_temp.feed('acceptance-test-%'), '0');
 PERFORM pg_temp.eq('a', pg_temp.one('acceptance-test-rehearsal'), '0');
 PERFORM pg_temp.eq('n', pg_temp.feed('rehearsal-e-%'), '1');
 PERFORM pg_temp.x('s', $q$update public.careers_jobs set summary='edited while active' where slug='acceptance-test-rehearsal'$q$);
 PERFORM pg_temp.eq('p', $q$select count(*) from public.careers_public_positions where slug like 'acceptance-test-%'$q$, '0');
 PERFORM pg_temp.eq('p', $q$select string_agg(event_type, ',' order by event_type) from public.careers_job_events where job_id=(select id from public.careers_jobs where slug='acceptance-test-rehearsal')$q$, 'created,published,updated');
 PERFORM pg_temp.f('n', $q$select count(*) from public.careers_jobs$q$, 'permission denied');
$t$);
SELECT pg_temp.test('E04', $t$  -- the public list itself refuses such a row, for the backend and for the owner
 PERFORM pg_temp.f('s', $q$insert into public.careers_public_positions(slug,published_at,payload) values('acceptance-test-forced',now(),'{}')$q$, 'careers_public_positions_no_acceptance');
 PERFORM pg_temp.f('p', $q$insert into public.careers_public_positions(slug,published_at,payload) values('acceptance-test-forced',now(),'{}')$q$, 'careers_public_positions_no_acceptance');
 PERFORM pg_temp.f('s', $q$update public.careers_public_positions set slug='acceptance-test-renamed' where slug='rehearsal-e-ext'$q$, 'careers_public_positions_no_acceptance');
 PERFORM pg_temp.eq('n', pg_temp.one('rehearsal-e-ext'), '1');
$t$);
SELECT pg_temp.test('E05', $t$  -- the marker is permanent in both directions
 PERFORM pg_temp.x('s', pg_temp.job('rehearsal-e-draft', 'native'));
 PERFORM pg_temp.f('s', $q$update public.careers_jobs set slug='acceptance-test-renamed' where slug='rehearsal-e-draft'$q$, 'marker of a vacancy is permanent');
 PERFORM pg_temp.x('s', pg_temp.job('acceptance-test-draft', 'native'));
 PERFORM pg_temp.f('s', $q$update public.careers_jobs set slug='rehearsal-e-unmarked' where slug='acceptance-test-draft'$q$, 'marker of a vacancy is permanent');
 PERFORM pg_temp.x('s', $q$update public.careers_jobs set slug='acceptance-test-draft-2' where slug='acceptance-test-draft'$q$);
 PERFORM pg_temp.x('s', $q$update public.careers_jobs set slug='rehearsal-e-draft-2' where slug='rehearsal-e-draft'$q$);
$t$);
SELECT pg_temp.test('E06', $t$  -- an acceptance-test vacancy is always native, confidential and without a client
 PERFORM pg_temp.f('s', pg_temp.job('acceptance-test-ext', 'external'), 'native, confidential and has no client');
 PERFORM pg_temp.f('s', $q$update public.careers_jobs set application_method='external', application_url='https://example.invalid/a' where slug='acceptance-test-draft-2'$q$, 'native, confidential and has no client');
 PERFORM pg_temp.f('s', $q$update public.careers_jobs set client_visibility='named' where slug='acceptance-test-draft-2'$q$, 'native, confidential and has no client');
 PERFORM pg_temp.sv('cl', 's', $q$insert into public.careers_clients(name) values('Fictional Rehearsal Client') returning id$q$);
 PERFORM pg_temp.f('s', $q$update public.careers_jobs set client_id='{cl}' where slug='acceptance-test-draft-2'$q$, 'native, confidential and has no client');
$t$);
SELECT pg_temp.test('E07', $t$  -- who may create one: the backend; not a visitor, not a signed-in session without the Admin role
 PERFORM pg_temp.f('n', pg_temp.job('acceptance-test-visitor', 'native'), 'permission denied');
 PERFORM pg_temp.sv('nobody', 'p', 'select gen_random_uuid()');
 PERFORM pg_temp.f('anobody', pg_temp.job('acceptance-test-outsider', 'native'), '');
 PERFORM pg_temp.eq('p', $q$select count(*) from public.careers_jobs where slug in ('acceptance-test-visitor','acceptance-test-outsider')$q$, '0');
 PERFORM pg_temp.ne('Editor refused, Admin allowed NOT EXECUTED here: this rehearsal creates no sign-in identity. Executed locally (recruiter suite P3) and in the hosted acceptance run');
$t$);
SELECT pg_temp.test('E08', $t$  -- applications: the database opens an attempt for it only for the backend; a visitor cannot call the operation at all
 PERFORM pg_temp.f('n', $q$select public.careers_upload_intent_open('acceptance-test-rehearsal', repeat('a',64), interval '30 minutes', 500, 5000)$q$, 'permission denied');
 PERFORM pg_temp.f('anobody', $q$select public.careers_upload_intent_open('acceptance-test-rehearsal', repeat('a',64), interval '30 minutes', 500, 5000)$q$, 'permission denied');
 PERFORM pg_temp.eq('s', $q$select (public.careers_upload_intent_open('acceptance-test-rehearsal', repeat('a',64), interval '30 minutes', 500, 5000))->>'ok'$q$, 'true');
 PERFORM pg_temp.eq('p', $q$select count(*) from public.careers_public_positions where slug like 'acceptance-test-%'$q$, '0');
 PERFORM pg_temp.x('s', $q$update public.careers_jobs set status='closed' where slug='acceptance-test-rehearsal'$q$);
 PERFORM pg_temp.eq('s', $q$select (public.careers_upload_intent_open('acceptance-test-rehearsal', repeat('b',64), interval '30 minutes', 500, 5000))->>'code'$q$, 'closed');
 PERFORM pg_temp.eq('n', pg_temp.feed('acceptance-test-%'), '0');
$t$);
SELECT pg_temp.switch('false');
SELECT pg_temp.test('E09', $t$  -- after the tests: the switch is off with its original text; the structure equals the state right after the migration
 PERFORM pg_temp.eq('p', 'select public.careers_native_applications_enabled()::text', 'false');
 PERFORM pg_temp.c(pg_temp.fp() = (SELECT v FROM ids WHERE k='fp1'), 'fingerprint after the tests differs from the fingerprint after the migration: '||pg_temp.fp());
 PERFORM pg_temp.c((SELECT concat_ws(',', (SELECT count(*) FROM public.careers_applications), (SELECT count(*) FROM public.careers_candidates), (SELECT count(*) FROM public.careers_application_documents)) ) = (SELECT substring(v from '^[0-9]+,[0-9]+,[0-9]+') FROM ids WHERE k='cnt0'), 'candidate records changed');
$t$);
