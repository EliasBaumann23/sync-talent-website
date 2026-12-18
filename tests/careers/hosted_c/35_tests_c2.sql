-- ===== MIGRATION C REVISION 2: INDEPENDENT REVIEW CORRECTIONS C-R01 TO C-R06 (switch still on, simulated) =====
SELECT pg_temp.test('C15', $t$  -- C-R01: every outstanding upload address counts until it can no longer be used
 DECLARE cap text := $q$select coalesce(r->>'code','opened') from public.careers_upload_intent_open('rehearsal-open-role','{TH}','15 minutes',%s,%s) r$q$; BEGIN
 PERFORM pg_temp.x('s', $q$update public.careers_upload_intents set created_at=now()-interval '3 hours'$q$);       -- everything earlier has lapsed
 PERFORM pg_temp.op('q1'); PERFORM pg_temp.op('q2'); PERFORM pg_temp.op('q3'); PERFORM pg_temp.op('q4');
 PERFORM pg_temp.rx('s', pg_temp.sq('q1', '{"email":"q1@example.invalid"}'), '^APP-');                              -- q1 finalized
 PERFORM pg_temp.x('s', $q$update public.careers_upload_intents set expires_at=clock_timestamp() where id='{q2}'$q$);                     -- q2 refused (invalid file): ended at once
 PERFORM pg_temp.x('s', $q$update public.careers_upload_intents set removed_at=now() where id='{q3}'$q$);                                 -- q3 removed early
 PERFORM pg_temp.x('s', $q$update public.careers_upload_intents set expires_at=clock_timestamp()-interval '1 minute' where id='{q4}'$q$); -- q4 lapsed
 PERFORM pg_temp.eq('s', format(cap, 4, 2000), 'busy'); PERFORM pg_temp.eq('s', format(cap, 500, 4), 'busy');
 PERFORM pg_temp.eq('s', format(cap, 5, 5), 'opened'); PERFORM pg_temp.eq('s', format(cap, 5, 2000), 'busy');       -- exactly four were counted, now five
 PERFORM pg_temp.x('s', $q$update public.careers_upload_intents set created_at=clock_timestamp()-interval '134 minutes' where created_at > now()-interval '2 hours'$q$);
 PERFORM pg_temp.eq('s', format(cap, 5, 2000), 'busy');                                                             -- still usable: still counted
 PERFORM pg_temp.x('s', $q$update public.careers_upload_intents set created_at=clock_timestamp()-interval '136 minutes' where created_at > now()-interval '170 minutes'$q$);
 PERFORM pg_temp.eq('s', format(cap, 1, 1), 'opened');                                                              -- nothing can arrive any more
 PERFORM pg_temp.eq('s', $q$select (created_at > now() and expires_at > created_at)::text from public.careers_upload_intents order by created_at desc limit 1$q$, 'true');  -- stamped with the real time
 END;
$t$);
SELECT pg_temp.test('C16', $t$  -- C-R02: an anonymized application or candidate cannot be traced back to the person
 DECLARE an text := $q$update public.careers_%s set anonymized_at=now() where id='{%s}'$q$; BEGIN
 PERFORM pg_temp.app('a'); PERFORM pg_temp.app('b', 'jo', 'Ana.Fictional@Example.invalid ', ',repeat_of', $q$,'{a}'$q$); PERFORM pg_temp.doc('a_d', 'a', 80);
 PERFORM pg_temp.sv('n', 'aE', $q$insert into public.careers_application_notes(application_id,body) values('{a}','Ana Ficticia called from +52 55 1111 1111') returning id$q$);
 PERFORM pg_temp.x('s', $q$insert into public.careers_consents(application_id,candidate_id,purpose,action,notice_id,language) values('{a}','{a_c}','recruitment','granted','{N}','en'),('{b}','{b_c}','recruitment','granted','{N}','en')$q$);
 PERFORM pg_temp.er('a_c', 'candidate_id');
 PERFORM pg_temp.f('s', format(an, 'applications', 'a'), 'Anonymization requires a recorded erasure');                 -- an entry for the person is not enough
 PERFORM pg_temp.er('a');
 PERFORM pg_temp.f('s', format(an, 'applications', 'a'), 'only after its documents are deleted');
 PERFORM pg_temp.x('s', $q${U}deleted_at=now() where id='{a_d}'$q$);
 PERFORM pg_temp.eq('s', $q$select (count(*)>0)::text from public.careers_application_events where application_id='{a}' and candidate_id='{a_c}'$q$, 'true');
 PERFORM pg_temp.x('s', format(an, 'applications', 'a'));
 PERFORM pg_temp.eq('s', $q$select coalesce(candidate_id::text, matched_candidate_id::text, repeat_of::text, 'no links') from public.careers_applications where id='{a}'$q$, 'no links');
 PERFORM pg_temp.eq('s', $q$select coalesce(repeat_of::text,'cleared') from public.careers_applications where id='{b}'$q$, 'cleared');
 PERFORM pg_temp.eq('s', $q$select (select original_filename from public.careers_application_documents where id='{a_d}')||'|'||(select body from public.careers_application_notes where id='{n}')$q$, '[redacted]|[redacted]');
 PERFORM pg_temp.eq('s', $q$select concat_ws(',', (select count(*) from public.careers_application_events where application_id='{a}' and candidate_id is not null), (select count(*) from public.careers_consents where application_id='{a}' and candidate_id is not null),
  (select count(*) from public.careers_consents where application_id='{a}'), (select (count(*)>=3)::text from public.careers_application_events where application_id='{a}'))$q$, '0,0,1,true');   -- rows kept, link gone
 PERFORM pg_temp.f('s', $q$insert into public.careers_applications(job_id,candidate_id,submitted_first_name,repeat_of) values('{jo}','{b_c}','Ana','{a}')$q$, 'cannot refer to an anonymized application');
 -- the exception in the append-only rule is exactly that one change
 PERFORM pg_temp.f('s', $q$update public.careers_application_events set candidate_id=null where application_id='{b}'$q$, 'append-only');
 PERFORM pg_temp.f('s', $q$update public.careers_consents set candidate_id=null where application_id='{b}'$q$, 'append-only');
 PERFORM pg_temp.f('s', $q$update public.careers_application_events set candidate_id='{b_c}' where application_id='{a}'$q$, 'append-only');
 PERFORM pg_temp.f('s', $q$update public.careers_application_events set event_type='x' where application_id='{a}'$q$, '');
 PERFORM pg_temp.f('s', $q$delete from public.careers_application_events where application_id='{a}'$q$, '');
 PERFORM pg_temp.f('aA', $q$update public.careers_application_events set candidate_id=null where application_id='{b}'$q$, '');
 -- candidates
 PERFORM pg_temp.er('b_c', 'candidate_id');
 PERFORM pg_temp.f('s', format(an, 'candidates', 'b_c'), 'only after its applications and merged records');
 PERFORM pg_temp.sv('sr', 's', $q$insert into public.careers_candidates(first_name,email,source,source_reference) values('Ana','sr@example.invalid','manual','Referred by Ana Ficticia') returning id$q$);
 PERFORM pg_temp.cand('dup', 'dup@example.invalid'); PERFORM pg_temp.x('aA', $q$update public.careers_candidates set merged_into='{sr}' where id='{dup}'$q$);
 PERFORM pg_temp.sv('m', 's', $q$insert into public.careers_applications(job_id,matched_candidate_id,match_status,submitted_first_name) values('{jo}','{sr}','suggested','Ana') returning id$q$);
 PERFORM pg_temp.er('sr', 'candidate_id'); PERFORM pg_temp.er('dup', 'candidate_id');
 PERFORM pg_temp.f('s', format(an, 'candidates', 'sr'), 'only after its applications and merged records');
 PERFORM pg_temp.x('s', format(an, 'candidates', 'dup'));
 PERFORM pg_temp.eq('s', $q$select coalesce(merged_into::text,'unlinked') from public.careers_candidates where id='{dup}'$q$, 'unlinked');
 PERFORM pg_temp.x('s', format(an, 'candidates', 'sr'));
 PERFORM pg_temp.eq('s', $q$select coalesce(source_reference,'empty')||'|'||source from public.careers_candidates where id='{sr}'$q$, 'empty|manual');
 PERFORM pg_temp.eq('s', $q$select coalesce(matched_candidate_id::text,'none')||'|'||match_status from public.careers_applications where id='{m}'$q$, 'none|rejected');
 PERFORM pg_temp.f('s', $q$update public.careers_candidates set source_reference='Ana again' where id='{sr}'$q$, '');
 -- the fingerprint of the submitted details goes too; a repeated submission is then refused, not answered
 PERFORM pg_temp.op('k9'); PERFORM pg_temp.sv('r9', 's', pg_temp.sq('k9', '{"email":"k9@example.invalid"}'));
 PERFORM pg_temp.sv('a9', 's', $q$select id from public.careers_applications where reference='{r9}'$q$);
 PERFORM pg_temp.x('s', $q${U}deleted_at=now() where application_id='{a9}'$q$); PERFORM pg_temp.er('a9'); PERFORM pg_temp.x('s', format(an, 'applications', 'a9'));
 PERFORM pg_temp.eq('s', $q$select coalesce(payload_sha256,'cleared') from public.careers_upload_intents where id='{k9}'$q$, 'cleared');
 PERFORM pg_temp.eq('s', pg_temp.sq('k9', '{"email":"k9@example.invalid"}'), 'conflict');
 END;
$t$);
SELECT pg_temp.test('C17', $t$  -- C-R04: deadlines are judged at the real current time (this whole rehearsal is one transaction, so now() stands still)
 BEGIN PERFORM pg_temp.op('k1'); PERFORM pg_temp.op('k2');
 PERFORM pg_temp.x('s', $q$update public.careers_upload_intents set expires_at=clock_timestamp()+interval '250 milliseconds' where id='{k1}'$q$);
 PERFORM pg_sleep(0.4);
 PERFORM pg_temp.eq('s', $q$select (expires_at > now() and expires_at <= clock_timestamp())::text from public.careers_upload_intents where id='{k1}'$q$, 'true');   -- valid by the transaction's clock, lapsed in reality
 PERFORM pg_temp.eq('s', pg_temp.sq('k1', '{"email":"k1@example.invalid"}'), 'attempt_expired');
 PERFORM pg_temp.x('aA', $q$update public.careers_jobs set expires_at=clock_timestamp()+interval '250 milliseconds' where id='{jo}'$q$);
 PERFORM pg_sleep(0.4);
 PERFORM pg_temp.eq('s', $q$select public.careers_upload_intent_open('rehearsal-open-role','{TH}','15 minutes',500,2000)->>'code'$q$, 'closed');
 PERFORM pg_temp.eq('s', pg_temp.sq('k2', '{"email":"k2@example.invalid"}'), 'closed');
 PERFORM pg_temp.f('s', $q$insert into public.careers_applications(job_id,submitted_first_name) values('{jo}','Ana')$q$, 'not accepting applications');
 PERFORM pg_temp.x('aA', $q$update public.careers_jobs set expires_at=null where id='{jo}'$q$);
 PERFORM pg_temp.rx('s', pg_temp.sq('k2', '{"email":"k2@example.invalid"}'), '^APP-');
 PERFORM pg_temp.ne('a deadline passing during a wait for a lock NOT EXECUTED: single session (isolated database: passed with separate connections)');
 END;
$t$);
SELECT pg_temp.test('C18', $t$  -- C-R05: existing guarantees. A document always has a valid checksum; a result without the same checksum cannot be stored
 BEGIN PERFORM pg_temp.app('a'); PERFORM pg_temp.doc('a_d', 'a', 81);
 PERFORM pg_temp.eq('p', $q$select attnotnull::text from pg_attribute where attrelid='public.careers_application_documents'::regclass and attname='sha256'$q$, 'true');
 PERFORM pg_temp.f('s', $q$update public.careers_application_documents set deleted_at=now() where id='{a_d}' and false; {DI}) values('{a}','66666666-6666-4666-8666-666666666682/77777777-7777-4777-8777-777777777782','cv.pdf','pdf',10,null)$q$, 'null value');
 PERFORM pg_temp.f('s', $q${DI}) values('{a}','66666666-6666-4666-8666-666666666683/77777777-7777-4777-8777-777777777783','cv.pdf','pdf',10,'abc')$q$, 'check constraint');
 PERFORM pg_temp.f('s', $q${U}sha256=repeat('e',64) where id='{a_d}'$q$, 'Document identity is permanent');
 PERFORM pg_temp.f('s', $q${U}inspection_status='passed', inspection_engine='pdf-structure-v1' where id='{a_d}'$q$, 'careers_documents_inspection_checksum_check');
 PERFORM pg_temp.f('s', $q${U}inspection_status='passed', inspection_engine='pdf-structure-v1', inspection_sha256=repeat('e',64) where id='{a_d}'$q$, 'careers_documents_inspection_checksum_check');
 PERFORM pg_temp.f('s', $q${U}scan_status='clean', scan_engine='clamav-1.5' where id='{a_d}'$q$, 'careers_documents_scan_checksum_check');
 PERFORM pg_temp.f('s', $q${U}scan_status='infected', scan_engine='clamav-1.5', scan_sha256=repeat('e',64) where id='{a_d}'$q$, 'careers_documents_scan_checksum_check');
 PERFORM pg_temp.eq('s', pg_temp.rc('a_d', NULL, 'passed', 'clean'), 'checksum_mismatch');
 PERFORM pg_temp.eq('s', $q$select concat_ws('|', inspection_status, scan_status, coalesce(inspection_sha256, scan_sha256, 'none'), released_at is null) from public.careers_application_documents where id='{a_d}'$q$, 'pending|failed|none|t');
 END;
$t$);
SELECT pg_temp.test('C19', $t$  -- C-R06: nothing personal, no link and no authorization after an erasure
 BEGIN PERFORM pg_temp.rel('a', 84);
 PERFORM pg_temp.x('s', pg_temp.gq2('a_d','a','E','w'));                                                           -- issued while the document was available
 PERFORM pg_temp.x('s', $q${U}deleted_at=now() where id='{a_d}'$q$); PERFORM pg_temp.er('a');
 PERFORM pg_temp.x('s', $q$update public.careers_applications set anonymized_at=now() where id='{a}'$q$);
 PERFORM pg_temp.eq('aE', pg_temp.ug('w'), 'refused');                                                             -- an unused authorization dies with the erasure
 PERFORM pg_temp.f('s', pg_temp.gq2('a_d','a','E','v'), 'Only a clean, released document');
 PERFORM pg_temp.f('s', $q$insert into public.careers_consents(application_id,purpose,action,notice_id,language) values('{a}','recruitment','granted','{N}','en')$q$, 'Consent cannot be recorded for an anonymized record');
 PERFORM pg_temp.f('aE', $q$insert into public.careers_application_notes(application_id,body) values('{a}','x')$q$, 'Notes cannot be added to an anonymized application');
 PERFORM pg_temp.eq('p', $q$select string_agg(p.proname, ',' order by p.proname) from pg_proc p where p.pronamespace='public'::regnamespace and p.prosrc like '%FOR SHARE%'$q$,
  'careers_guard_document,careers_guard_download_grant,careers_stamp_staff_row,careers_submit_application,careers_validate_application');     -- one strategy: every writer shares the row the erasure takes
 PERFORM pg_temp.ne('writes racing an erasure NOT EXECUTED: single session (isolated database: passed with separate connections)');
 END;
$t$);
-- ===== MIGRATION C REVISION 3: C-R07 AND C-R08 =====
SELECT pg_temp.test('C20', $t$  -- C-R07: a withdrawal never brings back a candidate link removed by an anonymization; the withdrawal itself is kept
 DECLARE w text := $q$insert into public.careers_consents(application_id,candidate_id,purpose,action,notice_id,language,provenance) values(%s,%s,'recruitment','withdrawn','{N}','en','staff_recorded') returning coalesce(candidate_id::text,'no candidate')$q$;
  n text := $q$select concat_ws(',', count(*), count(*) filter (where candidate_id is not null), count(*) filter (where action='withdrawn'), count(*) filter (where action='granted')) from public.careers_consents where application_id='{%s}'$q$; BEGIN
 PERFORM pg_temp.app('a'); PERFORM pg_temp.app('b'); PERFORM pg_temp.cand('oc', 'other.person@example.invalid');
 PERFORM pg_temp.x('s', $q$insert into public.careers_consents(application_id,candidate_id,purpose,action,notice_id,language) values('{a}','{a_c}','recruitment','granted','{N}','en'),('{b}','{b_c}','recruitment','granted','{N}','en')$q$);
 PERFORM pg_temp.er('a'); PERFORM pg_temp.x('s', $q$update public.careers_applications set anonymized_at=now() where id='{a}'$q$);
 PERFORM pg_temp.eq('aA', format(w, $q$'{a}'$q$, $q$'{a_c}'$q$), 'no candidate');                                    -- recorded, link not recreated
 PERFORM pg_temp.eq('s', format(w, $q$'{a}'$q$, $q$'{a_c}'$q$), 'no candidate');                                     -- the backend is bound too
 PERFORM pg_temp.eq('aA', format(w, $q$'{a}'$q$, 'null'), 'no candidate');
 PERFORM pg_temp.eq('s', format(n, 'a'), '4,0,3,1');                                                                  -- earlier consent kept as evidence; no candidate anywhere
 PERFORM pg_temp.eq('s', $q$select count(*)||','||count(*) filter (where candidate_id is not null) from public.careers_application_events where application_id='{a}' and event_type='consent_withdrawn'$q$, '3,0');
 PERFORM pg_temp.f('s', $q$insert into public.careers_consents(application_id,purpose,action,notice_id,language) values('{a}','recruitment','granted','{N}','en')$q$, 'Consent cannot be recorded for an anonymized record');
 -- legitimate withdrawals are unchanged
 PERFORM pg_temp.eq('aA', format(w, $q$'{b}'$q$, $q$'{b_c}'$q$), '{b_c}');
 PERFORM pg_temp.eq('aA', format(w, 'null', $q$'{b_c}'$q$), '{b_c}');
 PERFORM pg_temp.eq('aA', format(w, $q$'{b}'$q$, 'null'), 'no candidate');
 PERFORM pg_temp.eq('aA', format(w, $q$'{b}'$q$, $q$'{oc}'$q$), 'no candidate');                                     -- another person is never attached to this application
 PERFORM pg_temp.eq('s', format(n, 'b'), '4,2,3,1');
 PERFORM pg_temp.f('aE', format(w, $q$'{b}'$q$, $q$'{b_c}'$q$), '');
 PERFORM pg_temp.ne('a withdrawal racing an erasure, in both orders NOT EXECUTED: single session (isolated database: passed with separate connections)');
 END;
$t$);
SELECT pg_temp.test('C21', $t$  -- C-R08: the privacy notice is chosen again after the wait for the email lock and before the first write
 DECLARE tail text := $q$substr(prosrc, strpos(prosrc, 'pg_advisory_xact_lock'))$q$; BEGIN
 PERFORM pg_temp.eq('p', $q$select ((length(prosrc) - length(replace(prosrc, 'notice_changed', ''))) / length('notice_changed'))::text from pg_proc where pronamespace='public'::regnamespace and proname='careers_submit_application'$q$, '2');
 PERFORM pg_temp.eq('p', format($q$select (strpos(%1$s, 'notice_changed') between 1 and strpos(%1$s, 'INSERT INTO') - 1)::text from pg_proc where pronamespace='public'::regnamespace and proname='careers_submit_application'$q$, tail), 'true');
 PERFORM pg_temp.op('k5'); PERFORM pg_temp.rx('s', pg_temp.sq('k5', '{"email":"k5@example.invalid"}'), '^APP-');     -- an unchanged notice is still accepted
 PERFORM pg_temp.ne('a notice taking effect during the wait for a lock NOT EXECUTED: single session (isolated database: passed with separate connections)');
 END;
$t$);
