-- ===== MIGRATION C WITH NATIVE APPLICATIONS SWITCHED OFF (the real state) =====
INSERT INTO ids VALUES ('fp1', pg_temp.fp()), ('TK', repeat('t',40)), ('TH', encode(sha256(convert_to(repeat('t',40),'UTF8')),'hex')),
 ('F', '{"filename":"cv.pdf","size_bytes":2048,"sha256":"'||repeat('c',64)||'"}');
SELECT pg_temp.info('FINGERPRINT BEFORE '||(SELECT v FROM ids WHERE k='fp0')||' AFTER MIGRATION C '||(SELECT v FROM ids WHERE k='fp1'));
SELECT pg_temp.test('C01', $t$  -- baseline, real records untouched, structure and permissions as designed
 DECLARE fn text; BEGIN
 PERFORM pg_temp.c((SELECT v FROM ids WHERE k='fp0') = (SELECT v FROM ids WHERE k='fpre'), 'fingerprint before');
 PERFORM pg_temp.c((SELECT v FROM ids WHERE k='vac1') = (SELECT v FROM ids WHERE k='vac0'), 'vacancy checksum before '||(SELECT v FROM ids WHERE k='vac1'));
 PERFORM pg_temp.c((SELECT count(*)||' '||md5(coalesce(string_agg(to_jsonb(j)::text, '|' ORDER BY j.id), '')) FROM public.careers_jobs j) = (SELECT v FROM ids WHERE k='jobs0'), 'vacancies changed by the migration');
 PERFORM pg_temp.c((SELECT count(*)||' '||md5(coalesce(string_agg(to_jsonb(e)::text, '|' ORDER BY e.id), '')) FROM public.careers_job_events e) = (SELECT v FROM ids WHERE k='ev0'), 'vacancy history changed');
 PERFORM pg_temp.eq('p', $q$select concat_ws(',', (SELECT count(*) FROM public.careers_applications), (SELECT count(*) FROM public.careers_candidates), (SELECT count(*) FROM public.careers_application_documents),
   (SELECT count(*) FROM public.careers_consents), (SELECT count(*) FROM public.careers_privacy_notices), (SELECT count(*) FROM public.careers_upload_intents), (SELECT count(*) FROM public.careers_download_grants))$q$, (SELECT v FROM ids WHERE k='cnt0'));
 PERFORM pg_temp.eq('p', 'select public.careers_native_applications_enabled()::text', 'false');
 -- fingerprint lines: everything that existed and was not meant to change is identical
 PERFORM pg_temp.eq('p', $q$select count(*) from (select x from fp_pre except select x from pg_temp.fpl() x) q where x !~ '^(f public\.careers_(validate_application|validate_candidate|stamp_staff_row|guard_document|guard_download_grant|role)\(|t careers_(download_grants|application_documents|applications) |c careers_download_grants used_at |c careers_(application_documents|applications) |p careers_download_grants careers_grants_use_own |m |n public )'$q$, '0');
 PERFORM pg_temp.eq('p', $q$select string_agg(rolname||':'||rolcanlogin||rolsuper||rolbypassrls||rolinherit||rolcreaterole, ',') from pg_roles where rolname='sync_careers_grant_consumer'$q$, 'sync_careers_grant_consumer:falsefalsefalsefalsefalse');
 FOREACH fn IN ARRAY ARRAY[$q$public.careers_upload_intent_open('x','{TH}','15 minutes',5,5)$q$, $q$public.careers_submit_application(gen_random_uuid(),'{TH}','{}','{}')$q$, $q$public.careers_record_document_checks(gen_random_uuid(),'{H}','passed','e','clean','e')$q$] LOOP
  PERFORM pg_temp.f('n', 'select '||fn, 'permission denied'); PERFORM pg_temp.f('aA', 'select '||fn, 'permission denied'); PERFORM pg_temp.f('aO', 'select '||fn, 'permission denied'); END LOOP;
 PERFORM pg_temp.f('n', $q$select public.careers_use_download_grant('{TK}')$q$, 'permission denied'); PERFORM pg_temp.f('s', $q$select public.careers_use_download_grant('{TK}')$q$, 'permission denied');
 PERFORM pg_temp.f('aA', 'select token_sha256 from public.careers_upload_intents', 'permission denied');
 PERFORM pg_temp.f('aA', 'select inspection_sha256 from public.careers_application_documents', 'permission denied'); PERFORM pg_temp.f('aA', 'select scan_sha256 from public.careers_application_documents', 'permission denied');
 PERFORM pg_temp.f('aA', 'select sha256, storage_path from public.careers_application_documents', 'permission denied');
 END;
$t$);
SELECT pg_temp.test('C02', $t$  -- while native applications are off nothing can be opened, submitted or published
 PERFORM pg_temp.eq('s', $q$select public.careers_upload_intent_open('rehearsal-none','{TH}','15 minutes',5,5)->>'code'$q$, 'disabled');
 PERFORM pg_temp.x('aA', $q$insert into public.careers_jobs(slug,title,location_display,summary,about_opportunity,mandate,responsibilities,candidate_profile,opportunity_offers,public_company_description) values('rehearsal-c-off','Fictional Role','Mexico','S','A','M','R','P','O','D')$q$);
 PERFORM pg_temp.f('aA', $q$update public.careers_jobs set status='active' where slug='rehearsal-c-off'$q$, 'Native applications are not available yet');
 PERFORM pg_temp.sv('joff', 'p', $q$select id from public.careers_jobs where slug='rehearsal-c-off'$q$);
 PERFORM pg_temp.sv('ioff', 's', $q$insert into public.careers_upload_intents(job_id,storage_path,idempotency_key,expires_at,token_sha256) values('{joff}',gen_random_uuid()||'/'||gen_random_uuid(),gen_random_uuid(),now()+interval '10 minutes','{TH}') returning id$q$);
 PERFORM pg_temp.eq('s', $q$select public.careers_submit_application('{ioff}','{TH}','{"language":"en"}','{F}')->>'code'$q$, 'disabled');
 PERFORM pg_temp.eq('s', 'select count(*) from public.careers_applications', '0');
$t$);
