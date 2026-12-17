-- ===== MIGRATION B, AS INSTALLED (native applications switched off) =====
CREATE TEMP TABLE fp_post ON COMMIT DROP AS SELECT x FROM pg_temp.fpl() AS x;
INSERT INTO ids VALUES ('fp1', pg_temp.fp());
SELECT pg_temp.test('B01', $t$  -- existing vacancies keep their behaviour and destination, untouched
 PERFORM pg_temp.eq('p', $q$select count(*)||' '||md5(coalesce(string_agg((to_jsonb(j) - 'application_method')::text, '|' order by j.id), '')) from public.careers_jobs j$q$, '{jobs0}');
 PERFORM pg_temp.eq('p', $q$select count(*) from public.careers_jobs where application_method <> 'external'$q$, '0');
 PERFORM pg_temp.eq('p', $q$select count(*)||' '||md5(coalesce(string_agg(to_jsonb(e)::text, '|' order by e.id), '')) from public.careers_job_events e$q$, '{ev0}');
 PERFORM pg_temp.eq('p', $q$select count(*)||' '||md5(coalesce(string_agg(to_jsonb(p)::text, '|' order by p.slug), '')) from (select slug, published_at, expires_at, payload - 'application_method' as payload from public.careers_public_positions) p$q$, '{pos0}');
 PERFORM pg_temp.eq('p', $q$select count(*) from public.careers_public_positions where not (payload ? 'application_method') or payload->>'application_method' <> 'external'$q$, '0');
 PERFORM pg_temp.eq('p', 'select count(*) from public.careers_applications', '{apps0}');
$t$);
SELECT pg_temp.test('B02', $t$  -- an existing published vacancy stays public with the same address
 DECLARE j jsonb := pg_temp.feed('lg-active'); BEGIN
 PERFORM pg_temp.c(jsonb_array_length(j) = 1 AND j->0->>'application_url' = 'https://example.com/apply/lg-active' AND j->0->>'application_method' = 'external', 'feed '||left(j::text,120));
 PERFORM pg_temp.c(jsonb_array_length(pg_temp.feed('lg-hold')) = 0 AND jsonb_array_length(pg_temp.feed('lg-draft-url')) = 0, 'paused or draft vacancy visible'); END;
$t$);
SELECT pg_temp.test('B03', $t$  -- existing lifecycle with saves that never mention the method (as the current editor sends them)
 PERFORM pg_temp.x('aA', $q$update public.careers_jobs set title='Fictional Role 2', application_url='https://example.com/apply/changed', status='active' where slug='rehearsal-lg-active'$q$);
 PERFORM pg_temp.c(pg_temp.feed('lg-active')->0->>'application_url' = 'https://example.com/apply/changed' AND pg_temp.jv('lg-active','application_method') = 'external', 'edit of an active existing vacancy');
 PERFORM pg_temp.x('aA', $q$update public.careers_jobs set status='on_hold' where slug='rehearsal-lg-active'$q$);
 PERFORM pg_temp.x('aA', $q$update public.careers_jobs set status='active' where slug in ('rehearsal-lg-active','rehearsal-lg-hold','rehearsal-lg-draft-url')$q$);
 PERFORM pg_temp.c(jsonb_array_length(pg_temp.feed('lg-hold')) = 1 AND jsonb_array_length(pg_temp.feed('lg-draft-url')) = 1, 'reactivation or first publication of an existing vacancy');
 PERFORM pg_temp.x('aA', $q$update public.careers_jobs set status='closed' where slug='rehearsal-lg-hold'$q$);
 PERFORM pg_temp.f('aA', $q$update public.careers_jobs set status='active', location_display='Mexico', summary='S', about_opportunity='A', mandate='M', responsibilities='R', candidate_profile='P', opportunity_offers='O', public_company_description='D' where slug='rehearsal-lg-draft-nourl'$q$, 'A valid HTTPS application URL is required');
 PERFORM pg_temp.x('aE', $q$update public.careers_jobs set summary='Edited by the editor', application_url='https://example.com/apply/editor' where slug='rehearsal-lg-draft-nourl'$q$);
 PERFORM pg_temp.c(pg_temp.jv('lg-draft-nourl','application_method') = 'external', 'editor save changed the method');
$t$);
SELECT pg_temp.test('B04', $t$  -- new vacancies are native unless stated otherwise
 PERFORM pg_temp.x('aA', $q$insert into public.careers_jobs(slug,title) values('rehearsal-new-admin','New')$q$);
 PERFORM pg_temp.x('aE', $q$insert into public.careers_jobs(slug,title) values('rehearsal-new-editor','New')$q$);
 PERFORM pg_temp.x('s', $q$insert into public.careers_jobs(slug,title) values('rehearsal-new-backend','New')$q$);
 PERFORM pg_temp.eq('p', $q$select string_agg(application_method||':'||coalesce(application_url,'<null>'), ',') from public.careers_jobs where slug like 'rehearsal-new-%'$q$, 'native:<null>,native:<null>,native:<null>');
 PERFORM pg_temp.eq('p', $q$select column_default from information_schema.columns where table_schema='public' and table_name='careers_jobs' and column_name='application_method'$q$, $q$'native'::text$q$);
$t$);
SELECT pg_temp.test('B05', $t$  -- only the two methods exist
 PERFORM pg_temp.f('aA', $q$update public.careers_jobs set application_method='email' where slug='rehearsal-new-admin'$q$, 'careers_jobs_application_method_check');
 PERFORM pg_temp.f('aA', $q$update public.careers_jobs set application_method='' where slug='rehearsal-new-admin'$q$, 'careers_jobs_application_method_check');
 PERFORM pg_temp.f('aA', $q$update public.careers_jobs set application_method='Native' where slug='rehearsal-new-admin'$q$, 'careers_jobs_application_method_check');
 PERFORM pg_temp.f('aA', $q$update public.careers_jobs set application_method=null where slug='rehearsal-new-admin'$q$, 'null value');
 PERFORM pg_temp.f('s', $q$insert into public.careers_jobs(slug,title,application_method) values('rehearsal-bad-method','Bad','both')$q$, 'careers_jobs_application_method_check');
$t$);
SELECT pg_temp.test('B06', $t$  -- a native vacancy never stores an external address
 DECLARE r text; BEGIN FOREACH r IN ARRAY ARRAY['aA','aE','s'] LOOP
  PERFORM pg_temp.c(pg_temp.bj(r, 'native-url-'||lower(r), 'native', 'https://example.com/apply') LIKE '%A native vacancy cannot carry an external application URL%', 'insert native with address as '||r);
  PERFORM pg_temp.c(pg_temp.bj(r, 'default-url-'||lower(r), '', 'https://example.com/apply') LIKE '%A native vacancy cannot carry an external application URL%', 'insert default method with address as '||r);
 END LOOP; END;
 PERFORM pg_temp.f('aA', $q$update public.careers_jobs set application_url='https://example.com/apply' where slug='rehearsal-new-admin'$q$, 'A native vacancy cannot carry an external application URL');
 PERFORM pg_temp.f('aE', $q$update public.careers_jobs set application_url='' where slug='rehearsal-new-editor'$q$, 'A native vacancy cannot carry an external application URL');
 PERFORM pg_temp.f('s', $q$update public.careers_jobs set application_url='https://example.com/apply' where slug='rehearsal-new-backend'$q$, 'A native vacancy cannot carry an external application URL');
 PERFORM pg_temp.eq('p', $q$select count(*) from public.careers_jobs where application_method='native' and application_url is not null$q$, '0');
$t$);
SELECT pg_temp.test('B07', $t$  -- external destinations: same address rule as before
 DECLARE u text; BEGIN
 PERFORM pg_temp.c(pg_temp.bj('aA', 'ext', 'external', '') = '', 'external draft without address');
 PERFORM pg_temp.f('aA', $q$update public.careers_jobs set status='active' where slug='rehearsal-ext'$q$, 'A valid HTTPS application URL is required');
 FOREACH u IN ARRAY ARRAY['http://example.com/apply','javascript:alert(1)','https://example','https://exa mple.com/a','ftp://example.com/a','//example.com/a','https://','mailto:a@example.com',''] LOOP
  PERFORM pg_temp.f('aA', format($q$update public.careers_jobs set application_url=%L, status='active' where slug='rehearsal-ext'$q$, u), 'A valid HTTPS application URL is required'); END LOOP;
 PERFORM pg_temp.x('aA', $q$update public.careers_jobs set application_url='https://example.com/apply?ref=1', status='active' where slug='rehearsal-ext'$q$);
 PERFORM pg_temp.c(pg_temp.feed('ext')->0->>'application_url' = 'https://example.com/apply?ref=1' AND pg_temp.feed('ext')->0->>'application_method' = 'external', 'external vacancy not published as expected');
 PERFORM pg_temp.f('aA', $q$update public.careers_jobs set application_url=null where slug='rehearsal-ext'$q$, 'A valid HTTPS application URL is required');
 END;
$t$);
SELECT pg_temp.test('B08', $t$  -- a native vacancy cannot be published while native applications are switched off
 DECLARE r text; BEGIN
 PERFORM pg_temp.c(pg_temp.bj('aA', 'nat', 'native', '') = '', 'native draft');
 PERFORM pg_temp.eq('aA', 'select public.careers_native_applications_enabled()::text', 'false');
 FOREACH r IN ARRAY ARRAY['aA','s'] LOOP PERFORM pg_temp.f(r, $q$update public.careers_jobs set status='active' where slug='rehearsal-nat'$q$, 'Native applications are not available yet'); END LOOP;
 PERFORM pg_temp.f('aE', $q$update public.careers_jobs set status='active' where slug='rehearsal-nat'$q$, 'Editors can only manage Draft content');
 PERFORM pg_temp.f('aA', $q$insert into public.careers_jobs(slug,title,status) values('rehearsal-nat-direct','Direct','active')$q$, 'Create as Draft');
 PERFORM pg_temp.x('aA', $q$update public.careers_jobs set status='on_hold' where slug='rehearsal-nat'$q$);
 PERFORM pg_temp.f('aA', $q$update public.careers_jobs set status='active' where slug='rehearsal-nat'$q$, 'Native applications are not available yet');
 PERFORM pg_temp.x('aA', $q$update public.careers_jobs set status='draft' where slug='rehearsal-nat'$q$);
 PERFORM pg_temp.c(jsonb_array_length(pg_temp.feed('nat')) = 0, 'native vacancy is public');
 PERFORM pg_temp.eq('p', $q$select count(*) from public.careers_public_positions where payload->>'application_method' = 'native'$q$, '0');
 PERFORM pg_temp.eq('p', $q$select count(*) from public.careers_jobs where application_method='native' and (status='active' or published_at is not null)$q$, '0');
 END;
$t$);
SELECT pg_temp.test('B09', $t$  -- switching between methods
 PERFORM pg_temp.c(pg_temp.bj('aA', 'sw', 'external', 'https://example.com/apply/sw') = '', 'external draft');
 PERFORM pg_temp.f('aA', $q$update public.careers_jobs set application_method='native' where slug='rehearsal-sw'$q$, 'A native vacancy cannot carry an external application URL');
 PERFORM pg_temp.x('aA', $q$update public.careers_jobs set application_method='native', application_url=null where slug='rehearsal-sw'$q$);
 PERFORM pg_temp.x('aA', $q$update public.careers_jobs set application_method='external' where slug='rehearsal-sw'$q$);
 PERFORM pg_temp.f('aA', $q$update public.careers_jobs set status='active' where slug='rehearsal-sw'$q$, 'A valid HTTPS application URL is required');
 PERFORM pg_temp.x('aA', $q$update public.careers_jobs set application_method='native' where slug='rehearsal-sw'$q$);
 PERFORM pg_temp.x('aA', $q$update public.careers_jobs set application_method='external', application_url='https://example.com/apply/sw2', status='active' where slug='rehearsal-sw'$q$);
 PERFORM pg_temp.sv('sw_first', 'p', $q$select published_at from public.careers_jobs where slug='rehearsal-sw'$q$);
 -- active external -> native is refused while native applications are off; the vacancy stays public and unchanged
 PERFORM pg_temp.f('aA', $q$update public.careers_jobs set application_method='native', application_url=null where slug='rehearsal-sw'$q$, 'Native applications are not available yet');
 PERFORM pg_temp.f('s', $q$update public.careers_jobs set application_method='native', application_url=null where slug='rehearsal-sw'$q$, 'Native applications are not available yet');
 PERFORM pg_temp.c(pg_temp.feed('sw')->0->>'application_url' = 'https://example.com/apply/sw2' AND pg_temp.jv('sw','application_method') = 'external', 'refused switch altered the vacancy');
 -- a paused vacancy may be set to native, but then cannot be reactivated; back to external it can, with its first publication date kept
 PERFORM pg_temp.x('aA', $q$update public.careers_jobs set status='on_hold', application_method='native', application_url=null where slug='rehearsal-sw'$q$);
 PERFORM pg_temp.f('aA', $q$update public.careers_jobs set status='active' where slug='rehearsal-sw'$q$, 'Native applications are not available yet');
 PERFORM pg_temp.x('aA', $q$update public.careers_jobs set status='active', application_method='external', application_url='https://example.com/apply/sw3' where slug='rehearsal-sw'$q$);
 PERFORM pg_temp.eq('p', $q$select published_at from public.careers_jobs where slug='rehearsal-sw'$q$, '{sw_first}');
$t$);
SELECT pg_temp.test('B10', $t$  -- Admin, Editor, signed-in outsider and anonymous permissions
 PERFORM pg_temp.c(pg_temp.bj('aE', 'ed', 'external', 'https://example.com/apply/ed') = '', 'editor creates an external draft');
 PERFORM pg_temp.x('aE', $q$update public.careers_jobs set application_method='native', application_url=null where slug='rehearsal-ed'$q$);
 PERFORM pg_temp.x('aE', $q$update public.careers_jobs set application_method='external', application_url='https://example.com/apply/ed' where slug='rehearsal-ed'$q$);
 PERFORM pg_temp.f('aE', $q$update public.careers_jobs set status='active' where slug='rehearsal-ed'$q$, 'Editors can only manage Draft content');
 PERFORM pg_temp.eq('aE', $q$with u as (update public.careers_jobs set application_method='native', application_url=null where slug='rehearsal-sw' returning 1) select count(*) from u$q$, '0');
 PERFORM pg_temp.eq('aO', $q$with u as (update public.careers_jobs set application_method='native', application_url=null where slug='rehearsal-ed' returning 1) select count(*) from u$q$, '0');
 PERFORM pg_temp.eq('aL', $q$select count(*) from public.careers_jobs where slug='rehearsal-ed'$q$, '1');
 PERFORM pg_temp.x('p', $q$update public.careers_admin_users set active=false where user_id='{L}'$q$);
 PERFORM pg_temp.eq('aL', $q$select count(*) from public.careers_jobs$q$, '0');
 PERFORM pg_temp.f('aL', $q$insert into public.careers_jobs(slug,title,application_method) values('rehearsal-leaver','Bad','external')$q$, '');
 PERFORM pg_temp.x('p', $q$update public.careers_admin_users set active=true where user_id='{L}'$q$);
 PERFORM pg_temp.eq('aO', 'select count(*) from public.careers_jobs', '0');
 PERFORM pg_temp.f('aO', $q$insert into public.careers_jobs(slug,title,application_method) values('rehearsal-outsider-b','Bad','external')$q$, '');
 PERFORM pg_temp.f('n', 'select application_method from public.careers_jobs', 'permission denied');
 PERFORM pg_temp.f('n', $q$update public.careers_jobs set application_method='native'$q$, 'permission denied');
 PERFORM pg_temp.f('n', $q$insert into public.careers_jobs(slug,title,application_method) values('rehearsal-anon','Bad','external')$q$, 'permission denied');
 PERFORM pg_temp.f('n', 'select public.careers_native_applications_enabled()', 'permission denied');
 PERFORM pg_temp.f('n', 'select public.careers_public_payload(j) from public.careers_jobs j', 'permission denied');
 PERFORM pg_temp.eq('aO', 'select public.careers_native_applications_enabled()::text', 'false');
 PERFORM pg_temp.eq('p', $q$select has_function_privilege('anon','public.careers_native_applications_enabled()','EXECUTE')::text||has_function_privilege('public','public.careers_native_applications_enabled()','EXECUTE')::text$q$, 'falsefalse');
$t$);
SELECT pg_temp.test('B11', $t$  -- nobody reaching the database through the API can switch native applications on
 DECLARE r text; q text; BEGIN FOREACH r IN ARRAY ARRAY['n','aO','aE','aA','s'] LOOP
  FOREACH q IN ARRAY ARRAY[$q$create or replace function public.careers_native_applications_enabled() returns boolean language sql stable set search_path = pg_catalog as 'select true'$q$,
   'alter function public.careers_native_applications_enabled() owner to '||CASE left(r,1) WHEN 'n' THEN 'anon' WHEN 's' THEN 'service_role' ELSE 'authenticated' END,
   'drop function public.careers_native_applications_enabled()', 'alter function public.careers_native_applications_enabled() rename to careers_off'] LOOP
   PERFORM pg_temp.f(r, q, ''); END LOOP; END LOOP; END;
 PERFORM pg_temp.eq('p', 'select public.careers_native_applications_enabled()::text', 'false');
 PERFORM pg_temp.eq('p', $q$select pg_get_userbyid(proowner)||' '||prosecdef||' '||provolatile::text||' '||coalesce(proconfig::text,'') from pg_proc where oid='public.careers_native_applications_enabled()'::regprocedure$q$, current_user||' false s {search_path=pg_catalog}');
 PERFORM pg_temp.eq('p', $q$select count(*) from pg_proc where proname='careers_native_applications_enabled'$q$, '1');
$t$);
SELECT pg_temp.test('B12', $t$  -- no web application can be recorded while native applications are off, whatever the vacancy
 DECLARE j text; BEGIN PERFORM pg_temp.cand('c');
 PERFORM pg_temp.sv('jx', 'p', $q$select id from public.careers_jobs where slug='rehearsal-lg-active'$q$); PERFORM pg_temp.sv('jn', 'p', $q$select id from public.careers_jobs where slug='rehearsal-nat'$q$);
 PERFORM pg_temp.sv('jh', 'p', $q$select id from public.careers_jobs where slug='rehearsal-lg-hold'$q$);
 FOREACH j IN ARRAY ARRAY['jx','jn','jh'] LOOP
  PERFORM pg_temp.f('s', format($q$insert into public.careers_applications(job_id,candidate_id) values('{%s}','{c}')$q$, j), 'not accepting applications');
  PERFORM pg_temp.f('s', format($q$insert into public.careers_applications(job_id,candidate_id,source) values('{%s}','{c}','web_form')$q$, j), 'not accepting applications'); END LOOP;
 FOREACH j IN ARRAY ARRAY['aA','aE','aO','n'] LOOP PERFORM pg_temp.f(j, $q$insert into public.careers_applications(job_id,candidate_id) values('{jx}','{c}')$q$, ''); END LOOP;
 -- unchanged Migration A behaviour: records entered by other routes are not web applications and are not affected by the method
 PERFORM pg_temp.x('s', $q$insert into public.careers_applications(job_id,candidate_id,source) values('{jx}','{c}','manual')$q$);
 PERFORM pg_temp.x('s', $q$insert into public.careers_applications(job_id,candidate_id,source) values('{jh}','{c}','historical_import')$q$);
 PERFORM pg_temp.eq('p', $q$select count(*) from public.careers_applications where source='web_form'$q$, '0');
 END;
$t$);
SELECT pg_temp.test('B13', $t$  -- confidentiality and the public allowlist
 DECLARE k text; BEGIN
 PERFORM pg_temp.eq('p', $q$select string_agg(k, ',' order by k) from jsonb_object_keys((select payload from public.careers_public_positions where slug='rehearsal-lg-active')) k$q$,
  'about_opportunity,application_instructions,application_method,application_url,candidate_profile,city,country,employment_type,expires_at,function,industry,location_display,mandate,opportunity_offers,public_company_description,public_company_logo_url,public_company_name,public_company_website,published_at,reference,remote_eligibility,responsibilities,salary_currency,salary_max,salary_min,salary_notes,salary_period,seniority,slug,state_region,summary,title,work_model');
 -- what a native vacancy would publish: no address at all
 PERFORM pg_temp.eq('aA', $q$select (public.careers_public_payload(j)->>'application_method')||' '||coalesce(public.careers_public_payload(j)->>'application_url','<null>')||' '||(public.careers_public_payload(j) ? 'client_id')::text from public.careers_jobs j where slug='rehearsal-nat'$q$, 'native <null> false');
 -- a confidential client's name still cannot leave through the external address, and named clients still need approval
 PERFORM pg_temp.c(pg_temp.bj('aA', 'conf', 'external', 'https://example.com/apply') = '', 'confidential draft');
 PERFORM pg_temp.x('aA', $q$update public.careers_jobs set client_id='{CL}' where slug='rehearsal-conf'$q$);
 PERFORM pg_temp.f('aA', $q$update public.careers_jobs set application_url='https://secret.example/apply', status='active' where slug='rehearsal-conf'$q$, 'Private client information found');
 PERFORM pg_temp.f('aA', $q$update public.careers_jobs set application_instructions='Apply to Secret Client', status='active' where slug='rehearsal-conf'$q$, 'Private client information found');
 PERFORM pg_temp.x('aA', $q$update public.careers_jobs set status='active' where slug='rehearsal-conf'$q$);
 PERFORM pg_temp.c(position('secret' in lower(pg_temp.feed('conf')::text)) = 0 AND position(pg_temp.sub('{CL}') in pg_temp.feed('conf')::text) = 0, 'confidential value in the public feed');
 PERFORM pg_temp.x('aA', $q$update public.careers_jobs set status='on_hold', client_visibility='named', public_company_name='Named Fictional' where slug='rehearsal-conf'$q$);
 PERFORM pg_temp.f('aA', $q$update public.careers_jobs set status='active' where slug='rehearsal-conf'$q$, 'Named clients require separate Admin publication approval');
 PERFORM pg_temp.f('aE', $q$update public.careers_jobs set client_visibility='named', application_method='native', application_url=null where slug='rehearsal-ed'$q$, 'Only Admin may change sensitive confidentiality settings');
 -- anonymous visitors still reach vacancies only through the public function
 FOREACH k IN ARRAY ARRAY['careers_jobs','careers_public_positions','careers_clients','careers_applications'] LOOP PERFORM pg_temp.f('n', 'select * from public.'||k, 'permission denied'); END LOOP;
 END;
$t$);
SELECT pg_temp.test('B14', $t$  -- history
 PERFORM pg_temp.sv('jed', 'p', $q$select id from public.careers_jobs where slug='rehearsal-ed'$q$);
 PERFORM pg_temp.sv('n0', 'p', $q$select count(*)||','||count(*) filter (where event_type='updated' and actor_user_id='{A}') from public.careers_job_events where job_id='{jed}'$q$);
 PERFORM pg_temp.x('aA', $q$update public.careers_jobs set application_method='native', application_url=null where slug='rehearsal-ed'$q$);
 PERFORM pg_temp.eq('p', $q$select (count(*) - split_part('{n0}',',',1)::int)||','||(count(*) filter (where event_type='updated' and actor_user_id='{A}') - split_part('{n0}',',',2)::int) from public.careers_job_events where job_id='{jed}'$q$, '1,1');
 PERFORM pg_temp.f('aA', $q$update public.careers_job_events set event_type='forged' where job_id='{jed}'$q$, 'permission denied');
 PERFORM pg_temp.f('aA', $q$delete from public.careers_job_events where job_id='{jed}'$q$, 'permission denied');
$t$);
SELECT pg_temp.test('B15', $t$  -- structure: exactly the intended objects changed, nothing else
 DECLARE gone text; added text; BEGIN
 SELECT coalesce(string_agg(regexp_replace(x, ' src=.*$', ''), ' | ' ORDER BY x COLLATE "C"), '') INTO gone FROM (SELECT x FROM fp_pre EXCEPT SELECT x FROM fp_post) q;
 SELECT coalesce(string_agg(regexp_replace(x, ' src=.*$', ''), ' | ' ORDER BY x COLLATE "C"), '') INTO added FROM (SELECT x FROM fp_post EXCEPT SELECT x FROM fp_pre) q;
 PERFORM pg_temp.c((SELECT count(*) FROM (SELECT x FROM fp_pre EXCEPT SELECT x FROM fp_post) q) = 3 AND gone ~ '^f public\.careers_public_payload\(.* \| f public\.careers_validate_application\(\).* \| f public\.careers_validate_job\(\)', 'lines removed: '||gone);
 PERFORM pg_temp.c((SELECT count(*) FROM (SELECT x FROM fp_post EXCEPT SELECT x FROM fp_pre) q) = 7, 'lines added: '||added);
 -- the three replaced functions differ in their text only (owner, permissions, security mode, volatility and settings identical)
 PERFORM pg_temp.c((SELECT count(*) FROM (SELECT regexp_replace(x, ' src=.*$', '') FROM fp_pre WHERE x LIKE 'f %' INTERSECT SELECT regexp_replace(x, ' src=.*$', '') FROM fp_post WHERE x LIKE 'f %') q) = (SELECT count(*) FROM fp_pre WHERE x LIKE 'f %'), 'a function changed beyond its text');
 PERFORM pg_temp.c(added ~ 'c careers_jobs application_method text notnull=true acl= default=''native''::text' AND added ~ 'k careers_jobs careers_jobs_application_method_check true' AND added ~ 'k careers_jobs careers_jobs_native_without_url_check true'
  AND added ~ ('f public\.careers_native_applications_enabled\(\) returns boolean owner='||current_user||' acl=[^ ]* definer=false volatility=s config=\{search_path=pg_catalog\}'), 'unexpected new lines: '||added);
 PERFORM pg_temp.eq('p', $q$select string_agg(coalesce(r.rolname,'PUBLIC'), ',' order by coalesce(r.rolname,'PUBLIC')) from pg_proc p cross join lateral aclexplode(p.proacl) a left join pg_roles r on r.oid=a.grantee where p.oid='public.careers_native_applications_enabled()'::regprocedure and r.rolname is distinct from current_user$q$, 'authenticated,service_role');
 PERFORM pg_temp.eq('p', $q$select concat_ws(',', (select count(*) from pg_class where relnamespace='public'::regnamespace and relkind='r'), (select count(*) from pg_proc where pronamespace='public'::regnamespace) - 1,
   (select count(*) from pg_policy), (select count(*) from pg_trigger where not tgisinternal), (select count(*) from pg_index i join pg_class c on c.oid=i.indrelid where c.relnamespace='public'::regnamespace), (select count(*) from pg_roles), (select count(*) from pg_auth_members))$q$, '{cnt0}');
 PERFORM pg_temp.info('fingerprint before the migration '||pg_temp.sub('{fp0}')||'; immediately after '||pg_temp.sub('{fp1}')||'; search_path '||pg_temp.sub('{sp}'));
 PERFORM pg_temp.info('lines removed: '||gone); PERFORM pg_temp.info('lines added: '||added);
 END;
$t$);
