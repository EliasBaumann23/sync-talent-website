-- ===== AFTER MIGRATION D =====
INSERT INTO ids VALUES ('fp1', pg_temp.fp());
SELECT pg_temp.info('FINGERPRINT BEFORE '||(SELECT v FROM ids WHERE k='fp0')||' AFTER MIGRATION D '||(SELECT v FROM ids WHERE k='fp1'));
SELECT pg_temp.sv('jo', 's', $q$insert into public.careers_jobs(slug,title,application_method) values('rehearsal-d-role','Fictional Role','external') returning id$q$);
-- rc: one call of the recording function; answer as "code inspection scan releasable".
CREATE FUNCTION pg_temp.rc(d text, i text, s text, ie text DEFAULT 'insp-1', se text DEFAULT 'scan-1', sha text DEFAULT repeat('d',64)) RETURNS text LANGUAGE sql AS $f$
 SELECT format($q$select concat_ws(' ', r->>'code', r->>'inspection_status', r->>'scan_status', r->>'releasable') from public.careers_record_document_checks('{%s}',%L,%L,%L,%L,%L) r$q$, d, sha, i, ie, s, se) $f$;
-- st: the stored state as inspection|scan|attempts|error code|released.
CREATE FUNCTION pg_temp.st(d text) RETURNS text LANGUAGE sql AS $f$
 SELECT format($q$select concat_ws('|', inspection_status, scan_status, scan_attempts, coalesce(scan_last_error_code,'-'), released_at is not null) from public.careers_application_documents where id='{%s}'$q$, d) $f$;
CREATE FUNCTION pg_temp.nd(k text, n int) RETURNS void LANGUAGE plpgsql AS $f$ BEGIN PERFORM pg_temp.app('a'||k, 'jo', 'Ana.Fictional@Example.invalid ', ',source', $x$,'manual'$x$); PERFORM pg_temp.doc(k, 'a'||k, n); END $f$;   -- application a<k> with document <k>
CREATE FUNCTION pg_temp.rq(k text) RETURNS void LANGUAGE sql AS $f$ SELECT pg_temp.x('s', format($q${U}scan_status='pending' where id='{%s}'$q$, k)) $f$;       -- the backend queues a failed scan again
CREATE FUNCTION pg_temp.evs(k text) RETURNS text LANGUAGE sql AS $f$ SELECT format($q${EV} application_id='{a%s}' and event_type like 'document_%%'$q$, k) $f$;
-- Rehearsal-only: rewrites the reuse period inside the two functions, as the migration owner, to make expiry testable
-- within one transaction. The original text is restored afterwards and the fingerprint compared. Rolled back with everything else.
CREATE FUNCTION pg_temp.period(v text) RETURNS void LANGUAGE plpgsql AS $f$
DECLARE f oid; BEGIN FOREACH f IN ARRAY ARRAY['public.careers_guard_document()'::regprocedure::oid, 'public.careers_record_document_checks(uuid,text,text,text,text,text)'::regprocedure::oid] LOOP
 EXECUTE regexp_replace(pg_get_functiondef(f), 'interval ''[0-9]+ (hours|seconds)''', 'interval '''||v||'''', 'g'); END LOOP; END $f$;
