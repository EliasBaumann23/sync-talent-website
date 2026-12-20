SELECT pg_temp.test('D00', $t$  -- structure: only the two function bodies changed; owners, permissions, settings, records and the switch are as before
 PERFORM pg_temp.c((SELECT v FROM ids WHERE k='fp0') = (SELECT v FROM ids WHERE k='fpre'), 'fingerprint before');
 PERFORM pg_temp.c(split_part((SELECT v FROM ids WHERE k='fp1'), ' ', 2) = split_part((SELECT v FROM ids WHERE k='fp0'), ' ', 2), 'number of fingerprint lines changed');
 PERFORM pg_temp.eq('p', $q$select count(*)||' '||count(*) filter (where x ~ '^f public\.careers_(guard_document\(\)|record_document_checks\()') from (select x from fp_pre except select x from pg_temp.fpl() x) q$q$, '2 2');
 PERFORM pg_temp.eq('p', $q$select string_agg(proname||':'||pg_get_userbyid(proowner)||':'||prosecdef||':'||proconfig::text||':'||(select count(*) from regexp_matches(prosrc, 'interval ''24 hours''', 'g')), ',' order by proname) from pg_proc where pronamespace='public'::regnamespace and proname in ('careers_guard_document','careers_record_document_checks')$q$,
  'careers_guard_document:postgres:false:{search_path=pg_catalog}:1,careers_record_document_checks:postgres:false:{search_path=pg_catalog}:2');
 PERFORM pg_temp.c((SELECT count(*)||' '||md5(coalesce(string_agg(to_jsonb(j)::text, '|' ORDER BY j.id), '')) FROM public.careers_jobs j WHERE slug NOT LIKE 'rehearsal-%') = (SELECT v FROM ids WHERE k='jobs0'), 'vacancies changed by the migration');
 PERFORM pg_temp.eq('p', $q$select count(*) from public.careers_application_documents$q$, split_part((SELECT v FROM ids WHERE k='cnt0'), ',', 3));
 PERFORM pg_temp.eq('p', 'select public.careers_native_applications_enabled()::text', 'false');
$t$);
SELECT pg_temp.test('D01', $t$  -- 1. passed + error, then rejected + clean: the lone "passed" is never stored, the rejection stands
 PERFORM pg_temp.nd('d1', 1);
 PERFORM pg_temp.eq('s', pg_temp.rc('d1', 'passed', 'error'), 'pending failed false');
 PERFORM pg_temp.eq('s', pg_temp.st('d1'), 'pending|failed|1|scanner_error|f');
 PERFORM pg_temp.f('s', $q${U}{REL} where id='{d1}'$q$, 'violates check constraint');
 PERFORM pg_temp.rq('d1');
 PERFORM pg_temp.eq('s', pg_temp.rc('d1', 'rejected', 'clean', 'insp-2', 'scan-2'), 'rejected clean false');
 PERFORM pg_temp.f('s', $q${U}{REL} where id='{d1}'$q$, 'violates check constraint');
 PERFORM pg_temp.eq('s', pg_temp.rc('d1', 'passed', 'clean', 'insp-3', 'scan-3'), 'rejected clean false');
 PERFORM pg_temp.eq('s', $q$select inspection_engine||'|'||scan_engine from public.careers_application_documents where id='{d1}'$q$, 'insp-2|scan-2');
$t$);
SELECT pg_temp.test('D02', $t$  -- 2. error + clean, then passed + infected: the lone "clean" is never stored, the infection stands
 PERFORM pg_temp.nd('d2', 2);
 PERFORM pg_temp.eq('s', pg_temp.rc('d2', 'error', 'clean'), 'pending failed false');
 PERFORM pg_temp.eq('s', pg_temp.st('d2'), 'pending|failed|1|incomplete_inspection|f');
 PERFORM pg_temp.rq('d2');
 PERFORM pg_temp.eq('s', pg_temp.rc('d2', 'passed', 'infected', 'insp-2', 'scan-2'), 'passed infected false');
 PERFORM pg_temp.f('s', $q${U}{REL} where id='{d2}'$q$, 'violates check constraint');
 PERFORM pg_temp.eq('s', pg_temp.rc('d2', 'passed', 'clean', 'insp-3', 'scan-3'), 'passed infected false');
 PERFORM pg_temp.eq('s', pg_temp.st('d2'), 'passed|infected|2|-|f');
$t$);
SELECT pg_temp.test('D03', $t$  -- 3. a stored, unreleased pair followed by a rejection or an infection: the negative result replaces the positive one
 PERFORM pg_temp.nd('d3', 3); PERFORM pg_temp.nd('d4', 4); PERFORM pg_temp.nd('d5', 5); PERFORM pg_temp.nd('d6', 6); PERFORM pg_temp.nd('d7', 7);
 PERFORM pg_temp.eq('s', pg_temp.rc('d3', 'passed', 'clean'), 'passed clean true');
 PERFORM pg_temp.eq('s', pg_temp.rc('d3', 'rejected', 'clean', 'insp-2', 'scan-2'), 'rejected clean false');
 PERFORM pg_temp.f('s', $q${U}{REL} where id='{d3}'$q$, 'violates check constraint');
 PERFORM pg_temp.eq('s', pg_temp.rc('d4', 'passed', 'clean'), 'passed clean true');
 PERFORM pg_temp.eq('s', pg_temp.rc('d4', 'passed', 'infected', 'insp-2', 'scan-2'), 'passed infected false');
 PERFORM pg_temp.f('s', $q${U}{REL} where id='{d4}'$q$, 'violates check constraint');
 PERFORM pg_temp.eq('s', pg_temp.rc('d5', 'passed', 'clean'), 'passed clean true');
 PERFORM pg_temp.eq('s', pg_temp.rc('d5', 'rejected', 'error', 'insp-2'), 'rejected clean false');           -- a negative result beside an incomplete one still counts
 PERFORM pg_temp.eq('s', pg_temp.rc('d6', 'passed', 'clean'), 'passed clean true');
 PERFORM pg_temp.eq('s', pg_temp.rc('d6', 'error', 'infected', 'insp-2', 'scan-2'), 'passed infected false');
 PERFORM pg_temp.eq('s', pg_temp.rc('d7', 'passed', 'clean'), 'passed clean true');
 PERFORM pg_temp.eq('s', pg_temp.rc('d7', 'error', 'error'), 'passed clean true');                            -- an incomplete later inspection says nothing about the document: the pair of the complete one stands, the attempt is counted
 PERFORM pg_temp.eq('s', pg_temp.st('d7'), 'passed|clean|2|-|f');
 PERFORM pg_temp.eq('s', pg_temp.rc('d7', 'rejected', 'infected', 'insp-3', 'scan-3'), 'rejected infected false');
 PERFORM pg_temp.eq('s', $q$select inspection_engine||'|'||scan_engine||'|'||(inspection_sha256=sha256)||(scan_sha256=sha256) from public.careers_application_documents where id='{d7}'$q$, 'insp-3|scan-3|truetrue');
$t$);
SELECT pg_temp.test('D04', $t$  -- 4. partial successes of different inspections never combine; a pair comes from one call only
 PERFORM pg_temp.nd('d8', 8);
 PERFORM pg_temp.eq('s', pg_temp.rc('d8', 'passed', 'error', 'insp-A', 'scan-A'), 'pending failed false'); PERFORM pg_temp.rq('d8');
 PERFORM pg_temp.eq('s', pg_temp.rc('d8', 'error', 'clean', 'insp-B', 'scan-B'), 'pending failed false'); PERFORM pg_temp.rq('d8');
 PERFORM pg_temp.eq('s', pg_temp.rc('d8', 'passed', 'error', 'insp-C', 'scan-C'), 'pending failed false');
 PERFORM pg_temp.eq('s', pg_temp.rc('d8', 'passed', 'clean', 'insp-D', 'scan-D'), 'pending failed false');   -- a failed scan that was not queued again accepts nothing
 PERFORM pg_temp.eq('s', pg_temp.st('d8'), 'pending|failed|3|scanner_error|f');
 PERFORM pg_temp.eq('s', $q$select coalesce(inspection_engine, scan_engine, inspection_sha256, scan_sha256, inspected_at::text, scanned_at::text, 'nothing stored') from public.careers_application_documents where id='{d8}'$q$, 'nothing stored');
 PERFORM pg_temp.rq('d8');
 PERFORM pg_temp.eq('s', pg_temp.rc('d8', 'passed', 'clean', 'insp-E', 'scan-E'), 'passed clean true');
 PERFORM pg_temp.eq('s', $q$select inspection_engine||'|'||scan_engine||'|'||(inspected_at = scanned_at)||'|'||scan_attempts from public.careers_application_documents where id='{d8}'$q$, 'insp-E|scan-E|true|4');
$t$);
SELECT pg_temp.test('D05', $t$  -- 5. a negative result never becomes positive again, by the function or by a direct backend write
 PERFORM pg_temp.f('s', $q${U}inspection_status='passed', inspection_engine='x', inspection_sha256=sha256 where id='{d1}'$q$, 'An inspection result is final');
 PERFORM pg_temp.f('s', $q${U}inspection_status='pending' where id='{d1}'$q$, 'An inspection result is final');
 PERFORM pg_temp.f('s', $q${U}inspection_engine='other' where id='{d1}'$q$, 'An inspection result is final');
 PERFORM pg_temp.f('s', $q${U}scan_status='clean', scan_engine='x', scan_sha256=sha256 where id='{d2}'$q$, 'A scan verdict is final');
 PERFORM pg_temp.f('s', $q${U}scan_status='pending' where id='{d2}'$q$, 'A scan verdict is final');
 PERFORM pg_temp.f('s', $q${U}scan_status='failed' where id='{d2}'$q$, 'A scan verdict is final');
 PERFORM pg_temp.f('s', $q${U}scanned_at=now() where id='{d2}'$q$, 'A scan verdict is final');
 PERFORM pg_temp.eq('s', pg_temp.rc('d7', 'passed', 'clean'), 'rejected infected false');
 PERFORM pg_temp.x('s', $q${U}scan_status='pending' where id='{d1}'$q$);                                       -- the "clean" beside a rejection may be withdrawn; the rejection stays
 PERFORM pg_temp.eq('s', pg_temp.rc('d1', 'passed', 'clean'), 'rejected clean false');
$t$);
SELECT pg_temp.test('D08', $t$  -- 8. a pair stored within the reuse period permits the release, as a separate step
 PERFORM pg_temp.nd('d9', 9);
 PERFORM pg_temp.eq('s', pg_temp.rc('d9', 'passed', 'clean'), 'passed clean true');
 PERFORM pg_temp.x('s', $q${U}{REL} where id='{d9}'$q$);
 PERFORM pg_temp.eq('s', $q$select concat_ws('|', inspection_status, scan_status, bucket, released_at >= greatest(inspected_at, scanned_at), released_at <= clock_timestamp()) from public.careers_application_documents where id='{d9}'$q$, 'passed|clean|careers-cv|t|t');
$t$);
-- Rehearsal-only: the reuse period becomes 2 seconds so that expiry can be observed in this transaction.
SELECT pg_temp.period('2 seconds');
SELECT pg_temp.test('D06', $t$  -- 6. [period shortened to 2 seconds for this test] an expired pair authorizes no release and is withdrawn
 PERFORM pg_temp.nd('d10', 10); PERFORM pg_temp.nd('d11', 11); PERFORM pg_temp.nd('d12', 12); PERFORM pg_temp.nd('d13', 13);
 PERFORM pg_temp.eq('s', pg_temp.rc('d10', 'passed', 'clean'), 'passed clean true'); PERFORM pg_temp.eq('s', pg_temp.rc('d11', 'passed', 'clean'), 'passed clean true');
 PERFORM pg_temp.eq('s', pg_temp.rc('d12', 'passed', 'clean'), 'passed clean true'); PERFORM pg_temp.eq('s', pg_temp.rc('d13', 'passed', 'clean'), 'passed clean true');
 PERFORM pg_sleep(2.3);
 PERFORM pg_temp.eq('s', 'select (now() < clock_timestamp() - interval ''2 seconds'')::text', 'true');        -- the transaction time has not moved; the real time has
 PERFORM pg_temp.f('s', $q${U}{REL} where id='{d10}'$q$, 'The stored results are too old to release this document');
 PERFORM pg_temp.f('s', $q${U}{REL} where id='{d11}'$q$, 'The stored results are too old to release this document');
 PERFORM pg_temp.eq('s', pg_temp.rc('d11', 'error', 'error'), 'pending failed false');                         -- an incomplete fresh inspection: the expired pair is gone, the attempt is counted
 PERFORM pg_temp.eq('s', pg_temp.st('d11'), 'pending|failed|2|scanner_error|f');
 PERFORM pg_temp.f('s', $q${U}{REL} where id='{d11}'$q$, 'violates check constraint');
 PERFORM pg_temp.eq('s', pg_temp.rc('d12', 'rejected', 'clean', 'insp-2', 'scan-2'), 'rejected clean false');
 PERFORM pg_temp.eq('s', pg_temp.rc('d13', 'passed', 'error', 'insp-2'), 'pending failed false');              -- half of a fresh inspection does not revive the expired pair
$t$);
SELECT pg_temp.test('D07', $t$  -- 7. [period shortened] an expired pair is replaced by a fresh pair of one new inspection, which then permits the release
 PERFORM pg_temp.eq('s', pg_temp.rc('d10', 'passed', 'clean', 'insp-2', 'scan-2'), 'passed clean true');
 PERFORM pg_temp.eq('s', $q$select concat_ws('|', inspection_engine, scan_engine, inspected_at = scanned_at, inspected_at > now() + interval '2 seconds', scan_attempts, coalesce(scan_last_error_code,'-')) from public.careers_application_documents where id='{d10}'$q$, 'insp-2|scan-2|t|t|2|-');
 PERFORM pg_temp.x('s', $q${U}{REL} where id='{d10}'$q$);
 PERFORM pg_temp.eq('s', pg_temp.st('d10'), 'passed|clean|2|-|t');
 PERFORM pg_temp.eq('s', pg_temp.evs('d10'), 'document_inspection_passed,document_inspection_passed,document_inspection_pending,document_received,document_released,document_scan_clean,document_scan_clean,document_scan_pending');
$t$);
SELECT pg_temp.period('24 hours');
SELECT pg_temp.test('D09', $t$  -- 9. every incomplete inspection counts; the ceiling of 12 holds; nothing resets or skips the counter
 DECLARE i int; BEGIN
 PERFORM pg_temp.nd('d14', 14); PERFORM pg_temp.nd('d15', 15); PERFORM pg_temp.nd('d16', 16);
 FOR i IN 1..3 LOOP PERFORM pg_temp.eq('s', pg_temp.rc('d15', 'error', 'clean'), 'pending failed false'); PERFORM pg_temp.rq('d15'); END LOOP;   -- before Migration D this state stopped counting
 PERFORM pg_temp.eq('s', pg_temp.st('d15'), 'pending|pending|3|incomplete_inspection|f');
 -- revision 1: 12 attempts, queued again after each of the first 11 only (queueing after the 12th is refused, see D17); two more calls do not move the counter
 FOR i IN 1..14 LOOP PERFORM pg_temp.eq('s', pg_temp.rc('d14', CASE WHEN i % 2 = 0 THEN 'passed' ELSE 'error' END, 'error'), 'pending failed false'); IF i < 12 THEN PERFORM pg_temp.rq('d14'); END IF; END LOOP;
 PERFORM pg_temp.eq('s', pg_temp.st('d14'), 'pending|failed|12|scanner_error|f');
 PERFORM pg_temp.f('s', $q${U}scan_attempts=0 where id='{d14}'$q$, 'Scan attempts cannot be reset');
 PERFORM pg_temp.f('s', $q${U}scan_attempts=13 where id='{d14}'$q$, 'violates check constraint');
 PERFORM pg_temp.f('s', $q${U}scan_status='clean', scan_engine='x', scan_sha256=sha256, inspection_status='passed', inspection_engine='x', inspection_sha256=sha256 where id='{d14}'$q$, 'A scan verdict is final');
 PERFORM pg_temp.eq('s', pg_temp.rc('d16', 'passed', 'clean'), 'passed clean true');
 PERFORM pg_temp.eq('s', pg_temp.rc('d16', 'error', 'error', 'insp-1', 'scan-1', repeat('e',64)), 'checksum_mismatch');   -- the stored file changed: the pair is withdrawn and the attempt counted
 PERFORM pg_temp.eq('s', pg_temp.st('d16'), 'pending|failed|2|checksum_mismatch|f');
 PERFORM pg_temp.eq('s', pg_temp.rc('d16', 'passed', 'clean', '', 'scan-1'), 'malformed_result');
 END;
$t$);
SELECT pg_temp.test('D10', $t$  -- 10. visitors and signed-in sessions can neither run the function nor write documents; direct backend writes obey the same rules
 DECLARE r text; BEGIN
 PERFORM pg_temp.nd('d17', 17); PERFORM pg_temp.nd('d18', 18);
 FOREACH r IN ARRAY ARRAY['n','a'] LOOP
  PERFORM pg_temp.f(r, pg_temp.rc('d17', 'passed', 'clean'), 'permission denied');
  PERFORM pg_temp.f(r, $q${U}scan_status='failed' where id='{d17}'$q$, 'permission denied');
  PERFORM pg_temp.f(r, $q${U}{REL} where id='{d9}'$q$, 'permission denied');
  PERFORM pg_temp.f(r, $q${DI}) values('{ad17}','44444444-4444-4444-8444-444444444490/55555555-5555-4555-8555-555555555590','cv.pdf','pdf',2048,repeat('d',64))$q$, 'permission denied');
  PERFORM pg_temp.f(r, $q$delete from public.careers_application_documents where id='{d17}'$q$, 'permission denied');
 END LOOP;
 PERFORM pg_temp.f('s', $q$delete from public.careers_application_documents where id='{d17}'$q$, 'permission denied');
 PERFORM pg_temp.f('s', $q${U}inspection_status='passed', inspection_engine='x', inspection_sha256=sha256 where id='{d17}'$q$, 'stored and withdrawn only together');
 PERFORM pg_temp.f('s', $q${U}scan_status='clean', scan_engine='x', scan_sha256=sha256 where id='{d17}'$q$, 'stored and withdrawn only together');
 PERFORM pg_temp.f('s', $q${U}inspection_status='passed', inspection_engine='x', inspection_sha256=sha256, scan_status='failed' where id='{d17}'$q$, 'stored and withdrawn only together');
 PERFORM pg_temp.f('s', $q${U}inspection_status='passed', inspection_engine='x', inspection_sha256=sha256, scan_status='clean', scan_engine='y', scan_sha256=sha256, {REL} where id='{d17}'$q$, 'released in a separate step');
 PERFORM pg_temp.f('s', $q${U}inspection_status='passed', inspection_engine='x', inspection_sha256=repeat('e',64), scan_status='clean', scan_engine='y', scan_sha256=sha256 where id='{d17}'$q$, 'careers_documents_inspection_checksum_check');
 PERFORM pg_temp.eq('s', pg_temp.rc('d18', 'passed', 'clean'), 'passed clean true');
 PERFORM pg_temp.f('s', $q${U}inspection_engine='other' where id='{d18}'$q$, 'An inspection result is final');
 PERFORM pg_temp.f('s', $q${U}inspected_at=now()+interval '1 day', scanned_at=now()+interval '1 day' where id='{d18}'$q$, 'An inspection result is final');   -- the result times cannot be moved to extend the reuse period
 PERFORM pg_temp.f('s', $q${U}scanned_at=now()+interval '1 day' where id='{d18}'$q$, 'A scan verdict is final');
 PERFORM pg_temp.f('s', $q${U}inspection_status='pending' where id='{d18}'$q$, 'stored and withdrawn only together');
 PERFORM pg_temp.f('s', $q${U}scan_status='pending' where id='{d18}'$q$, 'stored and withdrawn only together');
 PERFORM pg_temp.f('s', $q${U}scan_status='failed' where id='{d18}'$q$, 'stored and withdrawn only together');
 PERFORM pg_temp.eq('s', pg_temp.st('d18'), 'passed|clean|1|-|f');
 END;
$t$);
SELECT pg_temp.test('D11', $t$  -- 11. concurrent inspection, release and erasure
 PERFORM pg_temp.ne('simultaneous recording, release and erasure NOT EXECUTED: a rolled-back rehearsal is a single session (isolated database: passed with separate connections, tests/careers/hosted_d/concurrency.sh)');
 PERFORM pg_temp.eq('s', pg_temp.st('d18'), 'passed|clean|1|-|f');
$t$);
SELECT pg_temp.test('D12', $t$  -- 12. the history records every stored, replaced and withdrawn result, once, with the engine that produced it
 PERFORM pg_temp.eq('s', pg_temp.evs('d1'), 'document_inspection_rejected,document_received,document_scan_clean,document_scan_clean,document_scan_failed,document_scan_pending,document_scan_pending');
 PERFORM pg_temp.eq('s', pg_temp.evs('d2'), 'document_inspection_passed,document_received,document_scan_failed,document_scan_infected,document_scan_pending');
 PERFORM pg_temp.eq('s', pg_temp.evs('d3'), 'document_inspection_passed,document_inspection_rejected,document_received,document_scan_clean');
 PERFORM pg_temp.eq('s', pg_temp.evs('d4'), 'document_inspection_passed,document_received,document_scan_clean,document_scan_infected');
 PERFORM pg_temp.eq('s', pg_temp.evs('d9'), 'document_inspection_passed,document_received,document_released,document_scan_clean');
 PERFORM pg_temp.eq('s', pg_temp.evs('d16'), 'document_inspection_passed,document_inspection_pending,document_received,document_scan_clean,document_scan_failed,document_scan_pending');
 PERFORM pg_temp.eq('s', $q$select string_agg(event_type||'='||coalesce(detail->>'engine','none'), ',' order by created_at, event_type) from public.careers_application_events where application_id='{ad3}' and event_type like 'document_%' and event_type <> 'document_received'$q$,
  'document_inspection_passed=insp-1,document_inspection_rejected=insp-2,document_scan_clean=scan-1');
 PERFORM pg_temp.eq('s', $q$select count(*) filter (where detail->>'document_id' = '{d10}')||'/'||count(*) from public.careers_application_events where application_id='{ad10}'$q$, '8/9');
 PERFORM pg_temp.f('s', $q$update public.careers_application_events set event_type='document_scan_clean' where application_id='{ad3}' and event_type='document_inspection_rejected'$q$, 'permission denied');
 PERFORM pg_temp.f('s', $q$delete from public.careers_application_events where application_id='{ad3}'$q$, 'permission denied');
$t$);
SELECT pg_temp.test('D13', $t$  -- 13. separate operations with one transaction time cannot build a pair (this whole rehearsal is one transaction)
 PERFORM pg_temp.nd('d19', 19);
 PERFORM pg_temp.eq('s', pg_temp.rc('d19', 'passed', 'error'), 'pending failed false'); PERFORM pg_temp.rq('d19');
 PERFORM pg_temp.eq('s', pg_temp.rc('d19', 'error', 'clean'), 'pending failed false'); PERFORM pg_temp.rq('d19');
 PERFORM pg_temp.f('s', $q${U}inspection_status='passed', inspection_engine='x', inspection_sha256=sha256, inspected_at=now() where id='{d19}'$q$, 'stored and withdrawn only together');
 PERFORM pg_temp.f('s', $q${U}scan_status='clean', scan_engine='x', scan_sha256=sha256, scanned_at=now() where id='{d19}'$q$, 'stored and withdrawn only together');
 PERFORM pg_temp.eq('s', pg_temp.st('d19'), 'pending|pending|2|incomplete_inspection|f');
 PERFORM pg_temp.eq('s', $q$select (now() = transaction_timestamp() and now() = (select min(created_at) from public.careers_application_events where application_id='{ad19}'))::text$q$, 'true');
 PERFORM pg_temp.f('s', $q${U}{REL} where id='{d19}'$q$, 'violates check constraint');
$t$);
SELECT pg_temp.test('D14', $t$  -- 14. a released document keeps every protection: results, checksum, bucket and release are final; deletion and redaction rules unchanged
 PERFORM pg_temp.eq('s', pg_temp.rc('d9', 'rejected', 'infected', 'insp-9', 'scan-9'), 'passed clean false');
 PERFORM pg_temp.eq('s', pg_temp.rc('d9', 'error', 'error', 'insp-9', 'scan-9', repeat('e',64)), 'checksum_mismatch');
 PERFORM pg_temp.eq('s', pg_temp.st('d9'), 'passed|clean|1|-|t');
 PERFORM pg_temp.eq('s', $q$select inspection_engine||'|'||scan_engine from public.careers_application_documents where id='{d9}'$q$, 'insp-1|scan-1');
 PERFORM pg_temp.f('s', $q${U}inspection_status='pending', scan_status='pending' where id='{d9}'$q$, 'An inspection result is final');
 PERFORM pg_temp.f('s', $q${U}inspection_status='rejected' where id='{d9}'$q$, 'An inspection result is final');
 PERFORM pg_temp.f('s', $q${U}scan_status='infected' where id='{d9}'$q$, 'A scan verdict is final');
 PERFORM pg_temp.f('s', $q${U}scan_engine='other' where id='{d9}'$q$, 'A scan verdict is final');
 PERFORM pg_temp.f('s', $q${U}bucket='careers-cv-quarantine' where id='{d9}'$q$, 'A released document cannot return to quarantine');
 PERFORM pg_temp.f('s', $q${U}released_at=now() where id='{d9}'$q$, 'A release cannot be altered');
 PERFORM pg_temp.f('s', $q${U}sha256=repeat('e',64) where id='{d9}'$q$, 'Document identity is permanent');
 PERFORM pg_temp.f('s', $q${U}original_filename='[redacted]' where id='{d9}'$q$, 'can only be redacted after anonymization');
 PERFORM pg_temp.x('s', $q${U}deleted_at=now() where id='{d18}'$q$);                                           -- an unreleased pair, then deletion
 PERFORM pg_temp.f('s', $q${U}{REL} where id='{d18}'$q$, 'A deleted document cannot be released');
 PERFORM pg_temp.eq('s', pg_temp.rc('d18', 'passed', 'clean'), 'document_removed');
 PERFORM pg_temp.f('s', $q${U}deleted_at=null where id='{d18}'$q$, 'A deleted document stays deleted');
$t$);
SELECT pg_temp.test('D16', $t$  -- revision 1 (D-02): an infection found while the scan status is "failed" is stored, timestamped, audited and final
 PERFORM pg_temp.nd('d30', 30); PERFORM pg_temp.nd('d31', 31);
 PERFORM pg_temp.eq('s', pg_temp.rc('d30', 'passed', 'error'), 'pending failed false');
 PERFORM pg_temp.eq('s', pg_temp.rc('d30', 'passed', 'infected', 'insp-2', 'scan-2'), 'passed infected false');          -- 1. failed -> infected
 PERFORM pg_temp.eq('s', pg_temp.st('d30'), 'passed|infected|1|-|f');
 PERFORM pg_temp.eq('s', $q$select concat_ws('|', scan_engine, scan_sha256 = sha256, scanned_at is not null, scanned_at = inspected_at, scanned_at > now()) from public.careers_application_documents where id='{d30}'$q$, 'scan-2|t|t|t|t');
 PERFORM pg_temp.eq('s', pg_temp.evs('d30'), 'document_inspection_passed,document_received,document_scan_failed,document_scan_infected');
 PERFORM pg_temp.eq('s', $q$select detail->>'engine' from public.careers_application_events where application_id='{ad30}' and event_type='document_scan_infected'$q$, 'scan-2');
 PERFORM pg_temp.eq('s', pg_temp.rc('d30', 'passed', 'clean', 'insp-3', 'scan-3'), 'passed infected false');             -- 2. a later clean verdict changes nothing
 PERFORM pg_temp.eq('s', pg_temp.st('d30'), 'passed|infected|1|-|f');
 PERFORM pg_temp.f('s', $q${U}scan_status='clean', scan_engine='x' where id='{d30}'$q$, 'A scan verdict is final');
 PERFORM pg_temp.f('s', $q${U}scan_status='pending' where id='{d30}'$q$, 'A scan verdict is final');
 PERFORM pg_temp.f('s', $q${U}scan_status='failed' where id='{d30}'$q$, 'A scan verdict is final');
 PERFORM pg_temp.f('s', $q${U}{REL} where id='{d30}'$q$, 'violates check constraint');                                    -- 3. never released
 PERFORM pg_temp.eq('s', pg_temp.rc('d31', 'error', 'clean'), 'pending failed false');                                   -- infection beside an incomplete inspection
 PERFORM pg_temp.eq('s', pg_temp.rc('d31', 'error', 'infected', 'insp-2', 'scan-2'), 'pending infected false');
 PERFORM pg_temp.eq('s', pg_temp.st('d31'), 'pending|infected|2|-|f');
 PERFORM pg_temp.eq('s', pg_temp.rc('d31', 'passed', 'clean', 'insp-3', 'scan-3'), 'passed infected false');             -- "passed" beside the infection is stored as before; the infection stands
 PERFORM pg_temp.f('s', $q${U}{REL} where id='{d31}'$q$, 'violates check constraint');
 PERFORM pg_temp.f('s', $q${U}scan_status='clean', scan_engine='x', scan_sha256=sha256 where id='{d30}' or id='{d31}'$q$, 'A scan verdict is final');
$t$);
SELECT pg_temp.test('D17', $t$  -- revision 1 (D-03): after 12 counted attempts nothing is queued again and no new pair is stored; negatives stay recordable
 PERFORM pg_temp.nd('d32', 32); PERFORM pg_temp.nd('d33', 33); PERFORM pg_temp.nd('d34', 34); PERFORM pg_temp.nd('d35', 35); PERFORM pg_temp.nd('d36', 36);
 FOR i IN 1..11 LOOP                                                                                                      -- 7. below the ceiling: fail, queue again, as before
  PERFORM pg_temp.x('s', pg_temp.rc('d32', 'error', 'error')); PERFORM pg_temp.rq('d32');
  PERFORM pg_temp.x('s', pg_temp.rc('d33', 'error', 'error')); PERFORM pg_temp.rq('d33');
  PERFORM pg_temp.x('s', pg_temp.rc('d34', 'error', 'error')); PERFORM pg_temp.rq('d34');
  PERFORM pg_temp.x('s', pg_temp.rc('d35', 'error', 'error')); PERFORM pg_temp.rq('d35');
 END LOOP;
 PERFORM pg_temp.eq('s', pg_temp.st('d32'), 'pending|pending|11|scanner_error|f');
 PERFORM pg_temp.eq('s', pg_temp.rc('d32', 'error', 'error'), 'pending failed false');                                   -- the 12th attempt
 PERFORM pg_temp.eq('s', pg_temp.st('d32'), 'pending|failed|12|scanner_error|f');
 PERFORM pg_temp.f('s', $q${U}scan_status='pending' where id='{d32}'$q$, 'The attempt ceiling is reached');               -- 4. failed -> pending refused at 12
 PERFORM pg_temp.eq('s', pg_temp.rc('d32', 'passed', 'clean', 'insp-2', 'scan-2'), 'pending failed false');
 PERFORM pg_temp.eq('s', pg_temp.rc('d32', 'error', 'error'), 'pending failed false');
 PERFORM pg_temp.eq('s', pg_temp.st('d32'), 'pending|failed|12|scanner_error|f');                                         -- the counter stays at 12
 PERFORM pg_temp.f('s', $q${U}scan_attempts=11 where id='{d32}'$q$, 'Scan attempts cannot be reset');
 PERFORM pg_temp.eq('s', pg_temp.rc('d32', 'passed', 'infected', 'insp-3', 'scan-3'), 'passed infected false');           -- 6. an infection at the ceiling is recorded
 PERFORM pg_temp.eq('s', pg_temp.st('d32'), 'passed|infected|12|-|f');
 -- a pair stored by the 12th attempt itself is valid; once withdrawn, the document is pending at the ceiling
 PERFORM pg_temp.eq('s', pg_temp.rc('d33', 'passed', 'clean'), 'passed clean true');
 PERFORM pg_temp.eq('s', pg_temp.st('d33'), 'passed|clean|12|-|f');
 PERFORM pg_temp.x('s', $q${U}inspection_status='pending', scan_status='pending' where id='{d33}'$q$);
 PERFORM pg_temp.f('s', $q${U}inspection_status='passed', inspection_engine='x', inspection_sha256=sha256, scan_status='clean', scan_engine='x', scan_sha256=sha256 where id='{d33}'$q$, 'The attempt ceiling is reached');   -- 5. direct table update
 PERFORM pg_temp.eq('s', pg_temp.rc('d33', 'passed', 'clean', 'insp-2', 'scan-2'), 'pending failed false');               -- 5. direct call of the recording function
 PERFORM pg_temp.eq('s', pg_temp.st('d33'), 'pending|failed|12|attempts_exhausted|f');
 PERFORM pg_temp.f('s', $q${U}scan_status='pending' where id='{d33}'$q$, 'The attempt ceiling is reached');
 PERFORM pg_temp.f('s', $q${U}{REL} where id='{d33}'$q$, 'violates check constraint');
 PERFORM pg_temp.eq('s', pg_temp.rc('d33', 'rejected', 'error', 'insp-3', 'scan-3'), 'rejected failed false');            -- 6. a rejection at the ceiling is recorded
 PERFORM pg_temp.eq('s', pg_temp.rc('d33', 'rejected', 'infected', 'insp-4', 'scan-4'), 'rejected infected false');
 PERFORM pg_temp.eq('s', pg_temp.st('d33'), 'rejected|infected|12|-|f');
 -- pending at the ceiling: a rejection beside a clean scan, and an infection, are still stored
 PERFORM pg_temp.eq('s', pg_temp.rc('d34', 'passed', 'clean'), 'passed clean true');
 PERFORM pg_temp.x('s', $q${U}inspection_status='pending', scan_status='pending' where id='{d34}'$q$);
 PERFORM pg_temp.eq('s', pg_temp.rc('d34', 'rejected', 'clean', 'insp-2', 'scan-2'), 'rejected clean false');
 PERFORM pg_temp.f('s', $q${U}{REL} where id='{d34}'$q$, 'violates check constraint');
 -- 7. the pair of the 12th attempt is released like any other; one failure and a retry below the ceiling behave as before
 PERFORM pg_temp.eq('s', pg_temp.rc('d35', 'passed', 'clean'), 'passed clean true');
 PERFORM pg_temp.x('s', $q${U}{REL} where id='{d35}'$q$);
 PERFORM pg_temp.eq('s', pg_temp.st('d35'), 'passed|clean|12|-|t');
 PERFORM pg_temp.eq('s', pg_temp.rc('d36', 'passed', 'error'), 'pending failed false'); PERFORM pg_temp.rq('d36');
 PERFORM pg_temp.eq('s', pg_temp.rc('d36', 'passed', 'clean', 'insp-2', 'scan-2'), 'passed clean true');
 PERFORM pg_temp.x('s', $q${U}{REL} where id='{d36}'$q$);
 PERFORM pg_temp.eq('s', pg_temp.st('d36'), 'passed|clean|2|-|t');
$t$);
SELECT pg_temp.test('D15', $t$  -- end state: the original function text is back, structure as immediately after the migration, real records untouched
 PERFORM pg_temp.c(pg_temp.fp() = (SELECT v FROM ids WHERE k='fp1'), 'structure changed during the tests: '||pg_temp.fp());
 PERFORM pg_temp.c((SELECT md5(coalesce(string_agg(to_jsonb(j)::text, '|' ORDER BY j.id), '')) FROM (SELECT id, reference, slug, title, status, application_url, published_at, expires_at, created_at, updated_at, updated_by FROM public.careers_jobs WHERE slug NOT LIKE 'rehearsal-%') j) = (SELECT v FROM ids WHERE k='vac0'), 'the existing vacancy changed');
 PERFORM pg_temp.c((SELECT count(*)||' '||md5(coalesce(string_agg(to_jsonb(e)::text, '|' ORDER BY e.id), '')) FROM public.careers_job_events e WHERE e.job_id <> (SELECT v FROM ids WHERE k='jo')::uuid) = (SELECT v FROM ids WHERE k='ev0'), 'vacancy history changed');
 PERFORM pg_temp.eq('p', $q$select count(*) from public.careers_applications a join public.careers_jobs j on j.id=a.job_id where j.slug not like 'rehearsal-%'$q$, split_part((SELECT v FROM ids WHERE k='cnt0'), ',', 1));
 PERFORM pg_temp.eq('p', 'select public.careers_native_applications_enabled()::text', 'false');
$t$);
