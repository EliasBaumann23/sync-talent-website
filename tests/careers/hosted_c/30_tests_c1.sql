-- ===== MIGRATION C TESTS WITH NATIVE APPLICATIONS SWITCHED ON (simulated) =====
-- Helpers. An attempt's token is forty identical letters; only its SHA-256 is stored, as in production.
CREATE FUNCTION pg_temp.th(ch text) RETURNS text LANGUAGE sql AS $f$ SELECT encode(sha256(convert_to(repeat(ch,40),'UTF8')),'hex') $f$;
CREATE FUNCTION pg_temp.op(k text, slug text DEFAULT 'rehearsal-open-role') RETURNS void LANGUAGE sql AS $f$
 SELECT pg_temp.sv(k, 's', format($q$select public.careers_upload_intent_open(%L,'{TH}','15 minutes',500,2000)->>'attempt_id'$q$, slug)) $f$;
CREATE FUNCTION pg_temp.pay(over text DEFAULT '{}') RETURNS text LANGUAGE sql AS $f$
 SELECT quote_literal((jsonb_build_object('first_name','Ana','last_name','Ficticia','email','Ana.C@Example.invalid','phone','+52 55 0000 0000','location','Puebla','position','Plant Manager',
  'language','en','notice_id','{N}','recruitment_consent',true,'talent_pool_consent',false) || over::jsonb)::text) $f$;
CREATE FUNCTION pg_temp.sq(k text, over text DEFAULT '{}', file text DEFAULT '{F}', tok text DEFAULT '{TH}') RETURNS text LANGUAGE sql AS $f$
 SELECT format($q$select coalesce(r->>'code', r->>'reference')||case when r->>'replayed'='true' then ' replayed' else '' end from public.careers_submit_application('{%s}',%L,%s::jsonb,%L::jsonb) r$q$, k, tok, pg_temp.pay(over), file) $f$;
CREATE FUNCTION pg_temp.cn() RETURNS text LANGUAGE sql AS $f$ SELECT pg_temp.v('p', $q$select concat_ws(',', (select count(*) from public.careers_applications), (select count(*) from public.careers_candidates),
 (select count(*) from public.careers_application_documents), (select count(*) from public.careers_consents), (select count(*) from public.careers_application_events))$q$) $f$;
CREATE FUNCTION pg_temp.gq2(d text, a text, uid text, ch text, life text DEFAULT '60 seconds') RETURNS text LANGUAGE sql AS $f$
 SELECT format($q$insert into public.careers_download_grants(document_id,application_id,actor_user_id,token_sha256,expires_at) values('{%s}','{%s}','{%s}','%s',now()+interval '%s') returning id$q$, d, a, uid, pg_temp.th(ch), life) $f$;
CREATE FUNCTION pg_temp.ug(ch text) RETURNS text LANGUAGE sql AS $f$ SELECT format($q$select coalesce(r->>'grant_id','refused') from public.careers_use_download_grant(repeat('%s',40)) r$q$, ch) $f$;
CREATE FUNCTION pg_temp.rc(d text, sha text, i text, s text, ie text DEFAULT 'pdf-structure-v1', se text DEFAULT 'clamav-1.5') RETURNS text LANGUAGE sql AS $f$
 SELECT format($q$select concat_ws(' ', r->>'code', r->>'inspection_status', r->>'scan_status', r->>'releasable') from public.careers_record_document_checks('{%s}',%L,%L,%L,%L,%L) r$q$, d, sha, i, ie, s, se) $f$;
CREATE FUNCTION pg_temp.er(k text, col text DEFAULT 'application_id', scope text DEFAULT 'anonymized') RETURNS void LANGUAGE sql AS $f$
 SELECT pg_temp.x('s', format($q$insert into public.careers_erasure_log(%s,scope,reason) values('{%s}',%L,'data_request')$q$, col, k, scope)) $f$;

SELECT pg_temp.test('C03', $t$  -- opening a submission attempt: eligible vacancies only, server-chosen location, caps
 DECLARE s text; BEGIN
 PERFORM pg_temp.rx('s', $q$select r->>'storage_path' from public.careers_upload_intent_open('rehearsal-open-role','{TH}','15 minutes',500,2000) r$q$, '^[0-9a-f-]{36}/[0-9a-f-]{36}$');
 PERFORM pg_temp.x('aA', $q$insert into public.careers_jobs(slug,title,location_display,summary,about_opportunity,mandate,responsibilities,candidate_profile,opportunity_offers,public_company_description,application_method,application_url) values('rehearsal-c-ext','Fictional Role','Mexico','S','A','M','R','P','O','D','external','https://example.com/apply')$q$);
 PERFORM pg_temp.x('aA', $q$update public.careers_jobs set status='active' where slug='rehearsal-c-ext'$q$);
 FOREACH s IN ARRAY ARRAY['rehearsal-c-ext','rehearsal-closed-role','rehearsal-draft-role','rehearsal-c-off','rehearsal-unknown',''] LOOP  -- external active, closed, draft, draft, unknown
  PERFORM pg_temp.eq('s', format($q$select public.careers_upload_intent_open(%L,'{TH}','15 minutes',500,2000)->>'code'$q$, s), 'closed'); END LOOP;
 PERFORM pg_temp.f('s', $q$select public.careers_upload_intent_open('rehearsal-open-role','short','15 minutes',5,5)$q$, 'Invalid submission attempt parameters');
 PERFORM pg_temp.f('s', $q$select public.careers_upload_intent_open('rehearsal-open-role','{TH}','3 hours',5,5)$q$, 'Invalid submission attempt parameters');
 PERFORM pg_temp.f('s', $q$select public.careers_upload_intent_open('rehearsal-open-role','{TH}','15 minutes',0,5)$q$, 'Invalid submission attempt parameters');
 -- caps on unfinished uploads (one already open for this vacancy from the first line)
 PERFORM pg_temp.eq('s', $q$select public.careers_upload_intent_open('rehearsal-open-role','{TH}','15 minutes',2,2000)->>'ok'$q$, 'true');
 PERFORM pg_temp.eq('s', $q$select public.careers_upload_intent_open('rehearsal-open-role','{TH}','15 minutes',2,2000)->>'code'$q$, 'busy');
 PERFORM pg_temp.eq('s', $q$select public.careers_upload_intent_open('rehearsal-open-role','{TH}','15 minutes',500,2)->>'code'$q$, 'busy');
 PERFORM pg_temp.eq('s', $q$select count(*)||' '||count(distinct storage_path)||' '||count(distinct idempotency_key)||' '||bool_and(consumed_at is null and expires_at > now() and expires_at <= clock_timestamp()+interval '15 minutes') from public.careers_upload_intents where job_id='{jo}'$q$, '2 2 2 true');
 FOREACH s IN ARRAY ARRAY['aA','aE','aO','n'] LOOP PERFORM pg_temp.f(s, 'select * from public.careers_upload_intents', 'permission denied'); END LOOP;
 END;
$t$);
SELECT pg_temp.test('C04', $t$  -- a valid fictional application: everything is written together
 DECLARE c0 text := pg_temp.cn(); BEGIN PERFORM pg_temp.op('i');
 PERFORM pg_temp.sv('ref', 's', pg_temp.sq('i'));
 PERFORM pg_temp.c((SELECT v FROM ids WHERE k='ref') ~ '^APP-[0-9]{4}-[0-9A-F]{10}$', 'reference '||(SELECT v FROM ids WHERE k='ref'));
 PERFORM pg_temp.sv('a', 's', $q$select id from public.careers_applications where reference='{ref}'$q$);
 PERFORM pg_temp.eq('s', $q$select concat_ws('|', status, match_status, source, language, submitted_email_normalized, (candidate_id is not null), (matched_candidate_id is null), (repeat_of is null), job_id) from public.careers_applications where id='{a}'$q$, 'new|new|web_form|en|ana.c@example.invalid|t|t|t|{jo}');
 PERFORM pg_temp.eq('s', $q$select concat_ws('|', c.first_name, c.email_normalized, c.talent_pool, c.identity_verified, c.source) from public.careers_candidates c join public.careers_applications a on a.candidate_id=c.id where a.id='{a}'$q$, 'Ana|ana.c@example.invalid|f|f|application');
 PERFORM pg_temp.eq('s', $q$select concat_ws('|', d.bucket, d.inspection_status, d.scan_status, d.size_bytes, d.original_filename, (d.sha256=repeat('c',64)), (d.storage_path=i.storage_path), (d.released_at is null)) from public.careers_application_documents d, public.careers_upload_intents i where d.application_id='{a}' and i.id='{i}'$q$, 'careers-cv-quarantine|pending|pending|2048|cv.pdf|t|t|t');
 PERFORM pg_temp.eq('s', $q$select string_agg(purpose||':'||action||':'||provenance||':'||language||':'||(notice_id='{N}')||':'||(candidate_id is not null), ',' order by purpose) from public.careers_consents where application_id='{a}'$q$, 'recruitment:granted:web_form:en:true:true,talent_pool:declined:web_form:en:true:true');
 PERFORM pg_temp.eq('s', $q$select (consumed_at is not null and payload_sha256 is not null)::text from public.careers_upload_intents where id='{i}'$q$, 'true');
 PERFORM pg_temp.eq('s', $q${EV} application_id='{a}'$q$, 'consent_declined,consent_granted,document_received,submitted');
 PERFORM pg_temp.c(pg_temp.cn() <> c0, 'nothing written');
 -- optional consent given: recorded separately, and only then is the person in the talent pool
 PERFORM pg_temp.op('i2'); PERFORM pg_temp.sv('ref2', 's', pg_temp.sq('i2', '{"email":"pool@example.invalid","talent_pool_consent":true,"language":"en"}'));
 PERFORM pg_temp.eq('s', $q$select string_agg(o.purpose||':'||o.action, ',' order by o.purpose)||'|'||bool_and(c.talent_pool) from public.careers_consents o join public.careers_applications a on a.id=o.application_id join public.careers_candidates c on c.id=a.candidate_id where a.reference='{ref2}'$q$, 'recruitment:granted,talent_pool:granted|true');
 END;
$t$);
SELECT pg_temp.test('C05', $t$  -- every refusal writes nothing at all
 DECLARE c0 text; cv text[]; BEGIN PERFORM pg_temp.op('i'); c0 := pg_temp.cn();
 FOREACH cv SLICE 1 IN ARRAY ARRAY[
  ['{"notice_id":"00000000-0000-4000-8000-000000000000"}','notice_changed'], ['{"notice_id":null}','notice_changed'], ['{"language":"es"}','notice_unavailable'], ['{"language":"fr"}','invalid'],
  ['{"recruitment_consent":false}','consent_required'], ['{"recruitment_consent":"true"}','consent_required'], ['{"recruitment_consent":null}','consent_required'],
  ['{"talent_pool_consent":null}','invalid'], ['{"talent_pool_consent":"yes"}','invalid'],
  ['{"first_name":"  "}','invalid'], ['{"last_name":null}','invalid'], ['{"email":"not-an-email"}','invalid'], ['{"email":"a b@example.invalid"}','invalid'], ['{"phone":""}','invalid'],
  ['{"location":""}','invalid'], ['{"position":null}','invalid'], ['{"first_name":{"x":1}}','invalid'], ['{"comments":["x"]}','invalid']] LOOP
  PERFORM pg_temp.eq('s', pg_temp.sq('i', cv[1]), cv[2]); END LOOP;
 PERFORM pg_temp.eq('s', pg_temp.sq('i', format('{"first_name":"%s"}', repeat('a',101))), 'invalid');
 PERFORM pg_temp.eq('s', pg_temp.sq('i', format('{"position":"%s"}', repeat('a',161))), 'invalid');
 PERFORM pg_temp.eq('s', pg_temp.sq('i', format('{"comments":"%s"}', repeat('a',4001))), 'invalid');
 FOREACH cv SLICE 1 IN ARRAY ARRAY[['{"filename":"cv.pdf","size_bytes":0,"sha256":"{H}"}'], ['{"filename":"cv.pdf","size_bytes":10485761,"sha256":"{H}"}'], ['{"filename":"cv.pdf","size_bytes":2048,"sha256":"abc"}'],
  ['{"filename":"","size_bytes":2048,"sha256":"{H}"}'], ['{"size_bytes":2048,"sha256":"{H}"}'], ['{"filename":"cv.pdf","size_bytes":"2048","sha256":"{H}"}'], ['null'], ['[]']] LOOP
  PERFORM pg_temp.eq('s', pg_temp.sq('i', '{}', cv[1]), 'cv_invalid'); END LOOP;
 PERFORM pg_temp.eq('s', pg_temp.sq('i', '{}', '{F}', pg_temp.th('z')), 'attempt_unknown');                       -- right attempt, wrong token
 PERFORM pg_temp.eq('s', $q$select public.careers_submit_application(gen_random_uuid(),'{TH}','{"language":"en"}','{F}')->>'code'$q$, 'attempt_unknown');
 PERFORM pg_temp.eq('s', $q$select public.careers_submit_application('{i}','{TH}','[]','{F}')->>'code'$q$, 'invalid');
 PERFORM pg_temp.c(pg_temp.cn() = c0, 'a refusal wrote something: '||pg_temp.cn()||' vs '||c0);
 PERFORM pg_temp.eq('s', $q$select (consumed_at is null)::text from public.careers_upload_intents where id='{i}'$q$, 'true');
 PERFORM pg_temp.x('s', $q$update public.careers_upload_intents set expires_at=now()-interval '1 second' where id='{i}'$q$);
 PERFORM pg_temp.eq('s', pg_temp.sq('i'), 'attempt_expired');
 PERFORM pg_temp.op('ir'); PERFORM pg_temp.x('s', $q$update public.careers_upload_intents set removed_at=now() where id='{ir}'$q$);
 PERFORM pg_temp.eq('s', pg_temp.sq('ir'), 'attempt_expired');
 PERFORM pg_temp.c(pg_temp.cn() = c0, 'an expired attempt wrote something');
 END;
$t$);
SELECT pg_temp.test('C06', $t$  -- repeated and duplicate submissions
 DECLARE c1 text; BEGIN PERFORM pg_temp.op('i');
 PERFORM pg_temp.sv('ref', 's', pg_temp.sq('i', '{"email":"dup@example.invalid"}')); c1 := pg_temp.cn();
 PERFORM pg_temp.eq('s', pg_temp.sq('i', '{"email":"dup@example.invalid"}'), '{ref} replayed');                       -- double click, browser retry, lost response
 PERFORM pg_temp.eq('s', pg_temp.sq('i', '{"email":"dup@example.invalid"}', 'null'), '{ref} replayed');               -- retry after the file has moved on
 PERFORM pg_temp.eq('s', pg_temp.sq('i', '{"email":"other@example.invalid"}'), 'conflict');                           -- same attempt, different details
 PERFORM pg_temp.eq('s', pg_temp.sq('i', '{"email":"dup@example.invalid","comments":"changed"}'), 'conflict');
 PERFORM pg_temp.eq('s', pg_temp.sq('i', '{"email":"dup@example.invalid"}', '{F}', pg_temp.th('z')), 'attempt_unknown'); -- a finished attempt reveals nothing without its token
 PERFORM pg_temp.c(pg_temp.cn() = c1, 'a retry wrote something');
 -- a separate, deliberate second application by the same email: accepted, flagged, never merged or overwritten
 PERFORM pg_temp.op('j'); PERFORM pg_temp.sv('ref2', 's', pg_temp.sq('j', '{"email":" DUP@example.invalid ","first_name":"Someone","last_name":"Else","phone":"+1 000 000 0000"}'));
 PERFORM pg_temp.c((SELECT v FROM ids WHERE k='ref2') ~ '^APP-' AND (SELECT v FROM ids WHERE k='ref2') <> (SELECT v FROM ids WHERE k='ref'), 'second application '||(SELECT v FROM ids WHERE k='ref2'));
 PERFORM pg_temp.eq('s', $q$select concat_ws('|', b.match_status, (b.candidate_id is null), (b.matched_candidate_id = a.candidate_id), (b.repeat_of = a.id), b.submitted_first_name) from public.careers_applications b, public.careers_applications a where b.reference='{ref2}' and a.reference='{ref}'$q$, 'suggested|t|t|t|Someone');
 PERFORM pg_temp.eq('s', $q$select count(*)||' '||string_agg(first_name||' '||phone, ',') from public.careers_candidates where email_normalized='dup@example.invalid'$q$, '1 Ana +52 55 0000 0000');
 PERFORM pg_temp.eq('s', $q$select string_agg(o.purpose||':'||o.action||':'||(o.candidate_id is null), ',' order by o.purpose) from public.careers_consents o join public.careers_applications b on b.id=o.application_id where b.reference='{ref2}'$q$, 'recruitment:granted:true,talent_pool:declined:true');
 PERFORM pg_temp.ne('two simultaneous finalizations of one attempt and of one email NOT EXECUTED: a rolled-back rehearsal is a single session (isolated database: passed with separate connections)');
 END;
$t$);
SELECT pg_temp.test('C07', $t$  -- a failure in the middle undoes the whole application
 DECLARE c0 text; BEGIN PERFORM pg_temp.app('o'); PERFORM pg_temp.op('i'); c0 := pg_temp.cn();
 -- another document already occupies this attempt's storage location: the document step fails after candidate and application were written
 PERFORM pg_temp.x('s', $q${DI}) select '{o}', storage_path,'cv.pdf','pdf',10,repeat('e',64) from public.careers_upload_intents where id='{i}'$q$); c0 := pg_temp.cn();
 PERFORM pg_temp.f('s', pg_temp.sq('i', '{"email":"partial@example.invalid"}'), 'duplicate key');
 PERFORM pg_temp.c(pg_temp.cn() = c0, 'partial records left behind: '||pg_temp.cn()||' vs '||c0);
 PERFORM pg_temp.eq('s', $q$select count(*) from public.careers_candidates where email_normalized='partial@example.invalid'$q$, '0');
 PERFORM pg_temp.eq('s', $q$select (consumed_at is null)::text from public.careers_upload_intents where id='{i}'$q$, 'true');
 END;
$t$);
SELECT pg_temp.test('C08', $t$  -- the vacancy is checked again at finalization
 DECLARE c0 text; BEGIN
 PERFORM pg_temp.x('aA', $q$insert into public.careers_jobs(slug,title,location_display,summary,about_opportunity,mandate,responsibilities,candidate_profile,opportunity_offers,public_company_description) values('rehearsal-c-closing','Fictional Role','Mexico','S','A','M','R','P','O','D')$q$);
 PERFORM pg_temp.x('aA', $q$update public.careers_jobs set status='active' where slug='rehearsal-c-closing'$q$);
 PERFORM pg_temp.op('i', 'rehearsal-c-closing'); PERFORM pg_temp.op('i2', 'rehearsal-c-closing'); PERFORM pg_temp.op('i3', 'rehearsal-c-closing'); PERFORM pg_temp.op('i4', 'rehearsal-c-closing'); c0 := pg_temp.cn();
 PERFORM pg_temp.sw(false); PERFORM pg_temp.eq('s', pg_temp.sq('i'), 'disabled'); PERFORM pg_temp.sw(true);        -- switched off during the upload
 PERFORM pg_temp.x('aA', $q$update public.careers_jobs set status='on_hold' where slug='rehearsal-c-closing'$q$);
 PERFORM pg_temp.eq('s', pg_temp.sq('i'), 'closed');                                                                 -- paused during the upload
 PERFORM pg_temp.x('aA', $q$update public.careers_jobs set status='active' where slug='rehearsal-c-closing'$q$);
 PERFORM pg_temp.x('aA', $q$update public.careers_jobs set application_method='external', application_url='https://example.com/apply' where slug='rehearsal-c-closing'$q$);
 PERFORM pg_temp.eq('s', pg_temp.sq('i2'), 'closed');                                                                -- changed to an external application during the upload
 PERFORM pg_temp.x('aA', $q$update public.careers_jobs set application_url=null, application_method='native' where slug='rehearsal-c-closing'$q$);
 PERFORM pg_temp.x('aA', $q$update public.careers_jobs set status='closed' where slug='rehearsal-c-closing'$q$);
 PERFORM pg_temp.eq('s', pg_temp.sq('i3'), 'closed');                                                                -- closed during the upload
 PERFORM pg_temp.c(pg_temp.cn() = c0, 'a refused finalization wrote something');
 PERFORM pg_temp.ne('vacancy expiring during the upload NOT EXECUTED: an expiry only passes as time passes and existing triggers are not switched off (isolated database: passed in real time); same limitation as 06 and B17');
 END;
$t$);
SELECT pg_temp.test('C09', $t$  -- anonymized applications: one-way, complete, and closed to every later write
 DECLARE cv text[]; r text; BEGIN PERFORM pg_temp.rel('a', 60); PERFORM pg_temp.cand('oc', 'other.person@example.invalid');
 PERFORM pg_temp.x('s', $q$update public.careers_applications set comments='Fictional comment', submitted_phone='+52 55 1111 1111', submitted_location='Puebla', submitted_position='Role', submitted_linkedin_url='https://www.linkedin.com/in/fictional' where id='{a}'$q$);
 PERFORM pg_temp.sv('n', 'aE', $q$insert into public.careers_application_notes(application_id,body) values('{a}','Fictional note') returning id$q$);
 PERFORM pg_temp.f('s', $q$update public.careers_applications set anonymized_at=now() where id='{a}'$q$, 'Anonymization requires a recorded erasure');
 PERFORM pg_temp.er('a', 'application_id', 'documents_deleted');
 PERFORM pg_temp.f('s', $q$update public.careers_applications set anonymized_at=now() where id='{a}'$q$, 'Anonymization requires a recorded erasure');
 PERFORM pg_temp.f('aA', $q$update public.careers_applications set anonymized_at=now() where id='{a}'$q$, 'permission denied');
 PERFORM pg_temp.er('a'); PERFORM pg_temp.x('s', $q${U}deleted_at=now() where id='{a_d}'$q$);                            -- revision 2: the file goes first (C16)
 PERFORM pg_temp.x('s', $q$update public.careers_applications set anonymized_at=now()-interval '1 year' where id='{a}'$q$);   -- the caller removes nothing itself
 PERFORM pg_temp.eq('s', $q$select concat_ws('|', (anonymized_at=now()), coalesce(submitted_first_name, submitted_last_name, submitted_email, submitted_email_normalized, submitted_phone, submitted_location, submitted_position, submitted_linkedin_url, comments, '<all empty>')) from public.careers_applications where id='{a}'$q$, 't|<all empty>');
 FOREACH cv SLICE 1 IN ARRAY ARRAY[['submitted_first_name',$q$'Ana'$q$],['submitted_last_name',$q$'F'$q$],['submitted_email',$q$'ana@example.invalid'$q$],['submitted_phone',$q$'1'$q$],['submitted_location',$q$'x'$q$],
  ['submitted_position',$q$'x'$q$],['submitted_linkedin_url',$q$'https://x'$q$],['comments',$q$'x'$q$],['anonymized_at','null'],['anonymized_at',$q$now()-interval '1 day'$q$],['candidate_id',$q$'{oc}'$q$],['matched_candidate_id',$q$'{oc}'$q$]] LOOP
  PERFORM pg_temp.f('s', format($q$update public.careers_applications set %s=%s where id='{a}'$q$, cv[1], cv[2]), 'cannot regain personal information');
  PERFORM pg_temp.f('p', format($q$update public.careers_applications set %s=%s where id='{a}'$q$, cv[1], cv[2]), ''); END LOOP;
 PERFORM pg_temp.x('s', $q$update public.careers_applications set retention_until=now() where id='{a}'$q$);                  -- non-personal housekeeping still possible
 FOREACH r IN ARRAY ARRAY['aA','aE'] LOOP
  PERFORM pg_temp.f(r, $q$insert into public.careers_application_notes(application_id,body) values('{a}','Ana Ficticia, ana@example.invalid')$q$, 'Notes cannot be added to an anonymized application');
  PERFORM pg_temp.f(r, $q$update public.careers_applications set status='in_review' where id='{a}'$q$, 'Anonymized applications cannot be changed'); END LOOP;
 PERFORM pg_temp.f('s', $q$insert into public.careers_consents(application_id,purpose,action,notice_id,language) values('{a}','talent_pool','granted','{N}','en')$q$, 'Consent cannot be recorded for an anonymized record');
 PERFORM pg_temp.x('aA', $q$insert into public.careers_consents(application_id,purpose,action,notice_id,language,provenance) values('{a}','recruitment','withdrawn','{N}','en','staff_recorded')$q$);
 PERFORM pg_temp.f('s', $q${DI}) values('{a}','66666666-6666-4666-8666-666666666661/77777777-7777-4777-8777-777777777761','ana-ficticia-cv.pdf','pdf',10,repeat('d',64))$q$, 'cannot be added to an anonymized application');
 PERFORM pg_temp.f('s', pg_temp.gq2('a_d','a','E','q'), 'Only a clean, released document');
 PERFORM pg_temp.f('s', $q${U}original_filename='ana-ficticia.pdf' where id='{a_d}'$q$, 'can only be redacted after anonymization');
 PERFORM pg_temp.x('s', $q${U}original_filename='[redacted]', deleted_at=now() where id='{a_d}'$q$);
 PERFORM pg_temp.f('s', $q${U}original_filename='cv.pdf' where id='{a_d}'$q$, 'can only be redacted after anonymization');
 PERFORM pg_temp.app('b'); PERFORM pg_temp.doc('b_d', 'b', 61);
 PERFORM pg_temp.f('s', $q${U}original_filename='[redacted]' where id='{b_d}'$q$, 'can only be redacted after anonymization');  -- not anonymized: the name is permanent
 PERFORM pg_temp.x('s', $q${U}inspection_status='passed', inspection_engine='pdf-structure-v1', inspection_sha256=sha256, scan_status='clean', scan_engine='clamav', scan_sha256=sha256 where id='{b_d}'$q$);
 PERFORM pg_temp.er('b'); PERFORM pg_temp.f('s', $q$update public.careers_applications set anonymized_at=now() where id='{b}'$q$, 'only after its documents are deleted');  -- revision 2: a releasable file cannot outlive its application
 PERFORM pg_temp.eq('s', $q${EV} application_id='{a}' and event_type in ('anonymized','consent_withdrawn','document_deleted')$q$, 'anonymized,consent_withdrawn,document_deleted');
 END;
$t$);
SELECT pg_temp.test('C10', $t$  -- anonymized candidates, and the note redaction that belongs to an erasure
 DECLARE cv text[]; red text := $q$update public.careers_application_notes set body='%s' where id='{n}'$q$; BEGIN
 PERFORM pg_temp.cand('g', 'gone@example.invalid'); PERFORM pg_temp.cand('tg', 'target@example.invalid');
 PERFORM pg_temp.x('aA', $q$update public.careers_candidates set current_location='Puebla', current_position='Role', linkedin_url='https://www.linkedin.com/in/x', talent_pool=true, retention_exception_note='Ana asked by phone' where id='{g}'$q$);
 PERFORM pg_temp.f('s', $q$update public.careers_candidates set anonymized_at=now() where id='{g}'$q$, 'Anonymization requires a recorded erasure');
 PERFORM pg_temp.f('aA', $q$update public.careers_candidates set anonymized_at=now() where id='{g}'$q$, 'permission denied');
 PERFORM pg_temp.er('g', 'candidate_id');
 PERFORM pg_temp.x('s', $q$update public.careers_candidates set anonymized_at=now() where id='{g}'$q$);
 PERFORM pg_temp.eq('s', $q$select concat_ws('|', (anonymized_at=now()), talent_pool, coalesce(first_name, last_name, email, email_normalized, phone, phone_normalized, current_location, current_position, linkedin_url, retention_exception_note, '<all empty>')) from public.careers_candidates where id='{g}'$q$, 't|f|<all empty>');
 FOREACH cv SLICE 1 IN ARRAY ARRAY[['first_name',$q$'Ana'$q$],['last_name',$q$'F'$q$],['email',$q$'ana@example.invalid'$q$],['phone',$q$'1'$q$],['current_location',$q$'x'$q$],['current_position',$q$'x'$q$],
  ['linkedin_url',$q$'https://x'$q$],['retention_exception_note',$q$'x'$q$],['talent_pool','true'],['anonymized_at','null'],['merged_into',$q$'{tg}'$q$],['identity_verified','true']] LOOP
  PERFORM pg_temp.f('s', format($q$update public.careers_candidates set %s=%s where id='{g}'$q$, cv[1], cv[2]), 'cannot regain personal information');
  PERFORM pg_temp.f('aA', format($q$update public.careers_candidates set %s=%s where id='{g}'$q$, cv[1], cv[2]), ''); END LOOP;
 PERFORM pg_temp.f('s', $q$insert into public.careers_applications(job_id,candidate_id,submitted_first_name) values('{jo}','{g}','Ana')$q$, 'cannot be linked to an anonymized or merged candidate');
 PERFORM pg_temp.f('s', $q$insert into public.careers_applications(job_id,matched_candidate_id,match_status,submitted_first_name) values('{jo}','{g}','suggested','Ana')$q$, 'cannot be linked to an anonymized or merged candidate');
 PERFORM pg_temp.f('s', $q$insert into public.careers_consents(candidate_id,purpose,action,notice_id,language) values('{g}','talent_pool','granted','{N}','en')$q$, 'Consent cannot be recorded for an anonymized record');
 PERFORM pg_temp.f('aA', $q$update public.careers_candidates set merged_into='{g}' where id='{tg}'$q$, 'only into an active, unmerged candidate');
 PERFORM pg_temp.eq('s', $q${EV} candidate_id='{g}' and event_type<>'candidate_created'$q$, 'candidate_anonymized,candidate_updated,candidate_updated');
 PERFORM pg_temp.eq('s', $q$select (lower(string_agg(detail::text, ' ')) ~ 'example\.invalid|ana|ficticia|phone,|puebla')::text from public.careers_application_events where candidate_id='{g}'$q$, 'false');
 -- note redaction: only the fixed marker, only by the backend, only after the erasure was recorded and the application anonymized
 PERFORM pg_temp.app('a'); PERFORM pg_temp.sv('n', 'aE', $q$insert into public.careers_application_notes(application_id,body) values('{a}','Fictional private remark about Ana') returning id$q$);
 PERFORM pg_temp.f('s', format(red, '[redacted]'), 'append-only'); PERFORM pg_temp.er('a', 'application_id', 'full');
 PERFORM pg_temp.f('s', format(red, '[redacted]'), 'append-only');                                                  -- recorded but not yet anonymized
 PERFORM pg_temp.x('s', $q$update public.careers_applications set anonymized_at=now() where id='{a}'$q$);
 PERFORM pg_temp.f('s', format(red, 'rewritten by the backend'), 'append-only'); PERFORM pg_temp.f('aA', format(red, '[redacted]'), 'permission denied'); PERFORM pg_temp.f('p', format(red, 'x'), 'append-only');
 PERFORM pg_temp.f('s', format(red, '[redacted]'), 'append-only');                                                  -- revision 2: already redacted by the anonymization itself
 PERFORM pg_temp.eq('s', $q$select body||'|'||author_user_id from public.careers_application_notes where id='{n}'$q$, '[redacted]|{E}');
 PERFORM pg_temp.eq('s', $q${EV} application_id='{a}' and event_type like 'note_%'$q$, 'note_added,note_redacted');
 PERFORM pg_temp.eq('s', $q$select (lower(string_agg(detail::text, ' ')) like '%remark%')::text from public.careers_application_events where application_id='{a}'$q$, 'false');
 END;
$t$);
SELECT pg_temp.test('C11', $t$  -- candidate links can never form a loop
 PERFORM pg_temp.cand('ca', 'a@example.invalid'); PERFORM pg_temp.cand('cb', 'b@example.invalid'); PERFORM pg_temp.cand('cc', 'c@example.invalid'); PERFORM pg_temp.cand('cd', 'd@example.invalid');
 PERFORM pg_temp.f('aA', $q$update public.careers_candidates set merged_into='{ca}' where id='{ca}'$q$, '');
 PERFORM pg_temp.f('aA', $q$update public.careers_candidates set merged_into=gen_random_uuid() where id='{ca}'$q$, 'only into an active, unmerged candidate');
 PERFORM pg_temp.eq('aE', $q$with u as (update public.careers_candidates set merged_into='{cb}' where id='{ca}' returning 1) select count(*) from u$q$, '0');
 PERFORM pg_temp.x('aA', $q$update public.careers_candidates set merged_into='{cb}' where id='{ca}'$q$);
 PERFORM pg_temp.f('aA', $q$update public.careers_candidates set merged_into='{ca}' where id='{cb}'$q$, 'only into an active, unmerged candidate');          -- two-step loop
 PERFORM pg_temp.f('aA', $q$update public.careers_candidates set merged_into='{cc}' where id='{cb}'$q$, 'others were merged into cannot itself be merged'); -- chain
 PERFORM pg_temp.f('aA', $q$update public.careers_candidates set merged_into='{ca}' where id='{cc}'$q$, 'only into an active, unmerged candidate');          -- into a merged record
 PERFORM pg_temp.f('s', $q$update public.careers_candidates set merged_into='{ca}' where id='{cb}'$q$, 'only into an active, unmerged candidate');           -- the backend is bound too
 PERFORM pg_temp.x('aA', $q$update public.careers_candidates set merged_into='{cb}' where id='{cc}'$q$);
 PERFORM pg_temp.f('aA', $q$update public.careers_candidates set merged_into='{cd}' where id='{cb}'$q$, 'others were merged into cannot itself be merged'); -- three-step loop attempt
 PERFORM pg_temp.f('s', $q$insert into public.careers_applications(job_id,candidate_id,submitted_first_name) values('{jo}','{ca}','Ana')$q$, 'cannot be linked to an anonymized or merged candidate');
 PERFORM pg_temp.sv('a', 's', $q$insert into public.careers_applications(job_id,matched_candidate_id,match_status,submitted_first_name) values('{jo}','{cd}','suggested','Ana') returning id$q$);
 PERFORM pg_temp.x('aA', $q$update public.careers_candidates set merged_into='{cb}' where id='{cd}'$q$);
 PERFORM pg_temp.f('aA', $q$update public.careers_applications set candidate_id='{cd}', match_status='confirmed' where id='{a}'$q$, 'cannot be linked to an anonymized or merged candidate');                    -- the suggestion has since been merged away
 PERFORM pg_temp.eq('s', $q$select count(*) from public.careers_candidates c where c.merged_into is not null and exists (select 1 from public.careers_candidates t where t.id=c.merged_into and t.merged_into is not null)$q$, '0');
 PERFORM pg_temp.ne('two opposite merges at the same moment NOT EXECUTED: single session (isolated database: passed with separate connections)');
$t$);
SELECT pg_temp.test('C12', $t$  -- download grants: no direct write; use only with the secret token, by the same active staff member, once
 DECLARE r text; BEGIN PERFORM pg_temp.rel('a', 62);
 PERFORM pg_temp.sv('g', 's', pg_temp.gq2('a_d','a','E','g'));
 FOREACH r IN ARRAY ARRAY['aE','aA','aO','s','n'] LOOP PERFORM pg_temp.f(r, $q$update public.careers_download_grants set used_at=now() where id='{g}'$q$, 'permission denied'); END LOOP;
 PERFORM pg_temp.f('aE', $q$update public.careers_download_grants set expires_at=now()+interval '1 day' where id='{g}'$q$, 'permission denied');
 PERFORM pg_temp.f('aE', $q$delete from public.careers_download_grants where id='{g}'$q$, 'permission denied');
 PERFORM pg_temp.f('aE', 'select token_sha256 from public.careers_download_grants', 'permission denied');
 PERFORM pg_temp.eq('aE', pg_temp.ug('x'), 'refused');                                       -- wrong token
 PERFORM pg_temp.eq('aE', $q$select coalesce(r->>'grant_id','refused') from public.careers_use_download_grant('{g}') r$q$, 'refused');   -- the grant's id is not its token
 PERFORM pg_temp.eq('aE', $q$select coalesce(r->>'grant_id','refused') from public.careers_use_download_grant(null) r$q$, 'refused');
 PERFORM pg_temp.eq('aA', pg_temp.ug('g'), 'refused');                                       -- another staff member, even an Admin, with the right token
 PERFORM pg_temp.eq('aO', pg_temp.ug('g'), 'refused');                                       -- a signed-in account without a Careers role
 PERFORM pg_temp.f('n', pg_temp.ug('g'), 'permission denied'); PERFORM pg_temp.f('s', pg_temp.ug('g'), 'permission denied'); PERFORM pg_temp.f('sE', pg_temp.ug('g'), 'permission denied');
 PERFORM pg_temp.eq('s', $q$select (used_at is null)::text from public.careers_download_grants where id='{g}'$q$, 'true');
 PERFORM pg_temp.eq('aE', $q$select concat_ws('|', r->>'ok', r->>'grant_id', r->>'document_id', r->>'application_id', (r ? 'storage_path')) from public.careers_use_download_grant(repeat('g',40)) r$q$, 'true|{g}|{a_d}|{a}|f');
 PERFORM pg_temp.eq('s', $q$select string_agg(event_type||':'||actor_user_id, ',' order by event_type) from public.careers_application_events where application_id='{a}' and event_type like 'cv_download%'$q$, 'cv_download_authorized:{E},cv_download_started:{E}');
 PERFORM pg_temp.eq('aE', pg_temp.ug('g'), 'refused');                                       -- second use
 PERFORM pg_temp.eq('s', $q$select count(*) from public.careers_application_events where application_id='{a}' and event_type='cv_download_started'$q$, '1');
 -- staff member deactivated after the grant was issued
 PERFORM pg_temp.sv('gl', 's', pg_temp.gq2('a_d','a','L','l'));
 PERFORM pg_temp.x('p', $q$update public.careers_admin_users set active=false where user_id='{L}'$q$);
 PERFORM pg_temp.eq('aL', pg_temp.ug('l'), 'refused'); PERFORM pg_temp.f('s', pg_temp.gq2('a_d','a','L','m'), 'active Careers staff only');
 PERFORM pg_temp.x('p', $q$update public.careers_admin_users set active=true where user_id='{L}'$q$);
 -- expired (a real 5 ms lifetime)
 PERFORM pg_temp.sv('gx', 's', pg_temp.gq2('a_d','a','A','e','5 milliseconds')); PERFORM pg_sleep(0.05);
 PERFORM pg_temp.eq('aA', pg_temp.ug('e'), 'refused');
 PERFORM pg_temp.f('s', pg_temp.gq2('a_d','a','A','f','6 minutes'), 'Invalid download grant lifetime');
 -- document removed after the grant was issued
 PERFORM pg_temp.sv('gd', 's', pg_temp.gq2('a_d','a','E','d'));
 PERFORM pg_temp.x('s', $q${U}deleted_at=now() where id='{a_d}'$q$);
 PERFORM pg_temp.eq('aE', pg_temp.ug('d'), 'refused'); PERFORM pg_temp.f('s', pg_temp.gq2('a_d','a','E','h'), 'Only a clean, released document');
 PERFORM pg_temp.eq('s', $q$select count(*) filter (where used_at is not null)||'/'||count(*) from public.careers_download_grants where application_id='{a}'$q$, '1/4');
 PERFORM pg_temp.ne('simultaneous uses of one grant NOT EXECUTED: single session (isolated database: passed with separate connections); carries test 39');
 END;
$t$);
SELECT pg_temp.test('C13', $t$  -- security results: each bound to the checksum of the examined file; both needed; nothing else releases
 DECLARE r text; BEGIN
 PERFORM pg_temp.app('a'); PERFORM pg_temp.doc('d', 'a', 70);                               -- fixture checksum: sixty-four letters d
 FOREACH r IN ARRAY ARRAY['aA','aE','aO','n'] LOOP PERFORM pg_temp.f(r, pg_temp.rc('d', repeat('d',64), 'passed', 'clean'), 'permission denied'); END LOOP;   -- unauthorized result submission
 PERFORM pg_temp.eq('s', pg_temp.rc('d', repeat('d',64), 'passed', 'error'), 'passed failed false');             -- inspection passed, scanner failed
 PERFORM pg_temp.f('s', $q${U}{REL} where id='{d}'$q$, 'violates check constraint');
 PERFORM pg_temp.eq('s', pg_temp.rc('d', repeat('d',64), 'passed', 'clean'), 'passed failed false');             -- a failed scan is not overwritten by a late answer
 PERFORM pg_temp.x('s', $q${U}scan_status='pending' where id='{d}'$q$);                                           -- queued again by the backend
 PERFORM pg_temp.eq('s', pg_temp.rc('d', repeat('d',64), 'rejected', 'clean'), 'passed clean true');             -- same document, both passed; the stored inspection result is final
 PERFORM pg_temp.eq('s', pg_temp.rc('d', repeat('d',64), 'passed', 'infected'), 'passed clean true');            -- repeated or contradicting later result changes nothing
 PERFORM pg_temp.eq('s', $q$select concat_ws('|', inspection_engine, scan_engine, (inspection_sha256=sha256), (scan_sha256=sha256), scan_attempts, bucket, (released_at is null)) from public.careers_application_documents where id='{d}'$q$, 'pdf-structure-v1|clamav-1.5|t|t|2|careers-cv-quarantine|t');
 PERFORM pg_temp.f('aA', $q${U}{REL} where id='{d}'$q$, 'permission denied'); PERFORM pg_temp.f('aE', $q${U}{REL} where id='{d}'$q$, 'permission denied');
 PERFORM pg_temp.x('s', $q${U}{REL} where id='{d}'$q$);
 PERFORM pg_temp.eq('s', $q${EV} application_id='{a}' and event_type like 'document_%'$q$, 'document_inspection_passed,document_received,document_released,document_scan_clean,document_scan_failed,document_scan_pending');
 -- malware scan passed, inspection missing
 PERFORM pg_temp.app('b'); PERFORM pg_temp.doc('d2', 'b', 71);
 PERFORM pg_temp.eq('s', pg_temp.rc('d2', repeat('d',64), 'error', 'clean'), 'pending clean false');
 PERFORM pg_temp.f('s', $q${U}{REL} where id='{d2}'$q$, 'violates check constraint');
 PERFORM pg_temp.eq('s', pg_temp.rc('d2', repeat('d',64), 'rejected', 'clean'), 'rejected clean false');         -- inspection rejects: never releasable
 PERFORM pg_temp.f('s', $q${U}{REL} where id='{d2}'$q$, 'violates check constraint');
 PERFORM pg_temp.eq('s', $q$select status from public.careers_applications where id='{b}'$q$, 'new');             -- the candidate is not rejected by a failed document
 -- result for other bytes, unknown values, missing engine: nothing is stored as a result
 PERFORM pg_temp.app('k'); PERFORM pg_temp.doc('d3', 'k', 72);
 PERFORM pg_temp.eq('s', pg_temp.rc('d3', repeat('e',64), 'passed', 'clean'), 'checksum_mismatch');
 PERFORM pg_temp.eq('s', $q$select concat_ws('|', inspection_status, scan_status, scan_attempts, scan_last_error_code, coalesce(inspection_sha256, scan_sha256, 'none')) from public.careers_application_documents where id='{d3}'$q$, 'pending|failed|1|checksum_mismatch|none');
 PERFORM pg_temp.x('s', $q${U}scan_status='pending' where id='{d3}'$q$);
 PERFORM pg_temp.eq('s', pg_temp.rc('d3', repeat('d',64), 'ok', 'clean'), 'malformed_result');
 PERFORM pg_temp.x('s', $q${U}scan_status='pending' where id='{d3}'$q$);
 PERFORM pg_temp.eq('s', pg_temp.rc('d3', repeat('d',64), 'passed', 'clean', '', 'clamav-1.5'), 'malformed_result');
 PERFORM pg_temp.eq('s', $q$select public.careers_record_document_checks('{d3}', repeat('d',64), null, null, 'clean', 'x')->>'code'$q$, 'malformed_result');
 PERFORM pg_temp.eq('s', $q$select public.careers_record_document_checks(gen_random_uuid(), repeat('d',64), 'passed', 'x', 'clean', 'x')->>'code'$q$, 'document_unknown');
 PERFORM pg_temp.eq('s', $q$select concat_ws('|', inspection_status, scan_status, scan_attempts) from public.careers_application_documents where id='{d3}'$q$, 'pending|failed|3');
 -- direct backend writes cannot bypass the binding
 PERFORM pg_temp.app('m'); PERFORM pg_temp.doc('d4', 'm', 73);
 PERFORM pg_temp.f('s', $q${U}inspection_status='passed', inspection_engine='x' where id='{d4}'$q$, 'careers_documents_inspection_checksum_check');
 PERFORM pg_temp.f('s', $q${U}inspection_status='passed', inspection_engine='x', inspection_sha256=repeat('e',64) where id='{d4}'$q$, 'careers_documents_inspection_checksum_check');
 PERFORM pg_temp.f('s', $q${U}scan_status='clean', scan_engine='x' where id='{d4}'$q$, 'careers_documents_scan_checksum_check');
 PERFORM pg_temp.f('s', $q${U}scan_status='clean', scan_engine='x', scan_sha256=repeat('e',64) where id='{d4}'$q$, 'careers_documents_scan_checksum_check');
 PERFORM pg_temp.f('s', $q${U}sha256=repeat('e',64) where id='{d4}'$q$, 'Document identity is permanent');       -- the bytes' checksum cannot be changed afterwards
 PERFORM pg_temp.f('s', $q${DI},inspection_sha256) values('{m}','66666666-6666-4666-8666-666666666673/77777777-7777-4777-8777-777777777773','cv.pdf','pdf',10,repeat('d',64),repeat('d',64))$q$, 'starts in quarantine with both checks pending');
 -- removed document; replacement starts a new lifecycle with both checks pending
 PERFORM pg_temp.x('s', $q${U}deleted_at=now() where id='{d4}'$q$);
 PERFORM pg_temp.eq('s', pg_temp.rc('d4', repeat('d',64), 'passed', 'clean'), 'document_removed');
 PERFORM pg_temp.doc('d5', 'm', 74);
 PERFORM pg_temp.eq('s', $q$select concat_ws('|', inspection_status, scan_status, bucket, coalesce(inspection_sha256, scan_sha256, 'none')) from public.careers_application_documents where id='{d5}'$q$, 'pending|pending|careers-cv-quarantine|none');
 PERFORM pg_temp.f('s', pg_temp.gq2('d5','m','E','r'), 'Only a clean, released document');
 END;
$t$);
