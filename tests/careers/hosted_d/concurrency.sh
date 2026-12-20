#!/usr/bin/env bash
# Migration D with SEPARATE CONNECTIONS, against the ISOLATED local database only (never the connected project).
# Covers what a single-session rollback rehearsal cannot: simultaneous recording, release and erasure, and the use of
# the real time after a lock wait. FICTIONAL data. Part K5 shortens the reuse period to 2 seconds in this local database.
set -uo pipefail; HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$HERE/../../.."; W=$(mktemp -d)
bash "$REPO/tests/careers/bootstrap_local_db.sh" "$REPO/docs/careers/proposed-applications-migration-d.sql" >/dev/null 2>&1
P="psql -h /tmp/careers-sql -p 5499 -U postgres -Atq -v ON_ERROR_STOP=1"; S="set role service_role;"
q() { $P -c "$S $1" 2>&1 | tail -1; }
JOB=$(q "insert into public.careers_jobs(slug,title,application_method) values('fictional-k','Fictional Role','external') returning id")
N=0; new() { N=$((N+1)); $P <<SQL | tail -1
$S
insert into public.careers_candidates(first_name,last_name,email,phone) values('Ana','Ficticia','k$N@example.invalid','+52 55 0000 0000') returning id as c \gset
insert into public.careers_applications(job_id,candidate_id,submitted_first_name,submitted_last_name,submitted_email,source) values('$JOB',:'c','Ana','Ficticia','k$N@example.invalid','manual') returning id as a \gset
insert into public.careers_application_documents(application_id,storage_path,original_filename,detected_type,size_bytes,sha256) values(:'a', gen_random_uuid()::text||'/'||gen_random_uuid()::text,'cv.pdf','pdf',2048,repeat('d',64)) returning id||' '||application_id;
SQL
}
rc() { echo "select concat_ws(' ', r->>'code', r->>'inspection_status', r->>'scan_status', r->>'releasable') from public.careers_record_document_checks('$1',repeat('d',64),'$2','insp','$3','scan') r"; }
REL="update public.careers_application_documents set bucket='careers-cv', released_at=now()"
st() { q "select concat_ws('|', inspection_status, scan_status, released_at is not null, deleted_at is not null) from public.careers_application_documents where id='$1'"; }
PASS=0; FAIL=0; ok() { if [ "$2" = "$3" ]; then PASS=$((PASS+1)); echo "PASS  $1"; else FAIL=$((FAIL+1)); echo "FAIL  $1"; echo "        want [$3] got [$2]"; fi; }

# K1: a complete positive and a negative recording arrive together, 20 documents: the negative always stands.
R=""; for i in $(seq 1 20); do set -- $(new); D=$1; q "$(rc $D passed clean)" >/dev/null & q "$(rc $D rejected clean)" >/dev/null & wait; R="$R$(st $D) "; done
ok "K1 simultaneous positive pair and rejection, 20 documents: always rejected, never releasable" "$(echo $R | tr ' ' '\n' | sort -u | tr '\n' ' ')" "rejected|clean|f|f "
# K2: release and a later infection arrive together, 20 documents: either released with its pair intact, or infected and not released.
R=""; for i in $(seq 1 20); do set -- $(new); D=$1; q "$(rc $D passed clean)" >/dev/null; if [ $((i % 2)) = 0 ]; then q "$REL where id='$D'" >/dev/null 2>&1 & q "$(rc $D passed infected)" >/dev/null & else q "$(rc $D passed infected)" >/dev/null & q "$REL where id='$D'" >/dev/null 2>&1 & fi; wait; R="$R$(st $D) "; done
BAD=$(echo $R | tr ' ' '\n' | grep -vxE 'passed\|clean\|t\|f|passed\|infected\|f\|f' | wc -l); SEEN=$(echo $R | tr ' ' '\n' | sort -u | tr '\n' ' ')
ok "K2 simultaneous release and infection, 20 documents: never released with a negative result (outcomes seen: $SEEN)" "$BAD" "0"
# K3: a recording holds the document while a release arrives: the release waits, then sees the rejection.
set -- $(new); D=$1; q "$(rc $D passed clean)" >/dev/null
( $P -c "$S begin; $(rc $D rejected clean); select pg_sleep(1.5); commit;" >/dev/null 2>&1 ) & sleep 0.4; T0=$(date +%s.%N)
OUT=$($P -c "$S $REL where id='$D'" 2>&1); T1=$(date +%s.%N); wait
ok "K3 release issued during a recording waits for it and is then refused" "$(echo "$OUT" | grep -o 'violates check constraint') waited=$(python3 -c "print($T1-$T0 > 0.8)") $(st $D)" "violates check constraint waited=True rejected|clean|f|f"
# K4: an erasure in progress (documents deleted, application anonymized) against a release and a recording.
set -- $(new); D=$1; A=$2; q "$(rc $D passed clean)" >/dev/null
( $P -c "$S begin; insert into public.careers_erasure_log(application_id,scope,reason) values('$A','anonymized','retention'); update public.careers_application_documents set deleted_at=now() where id='$D'; update public.careers_applications set status='withdrawn', anonymized_at=now() where id='$A'; select pg_sleep(1.5); commit;" >$W/k4 2>&1 ) & sleep 0.4
$P -c "$S $REL where id='$D'" >$W/k4r 2>&1 & O2=$(q "$(rc $D passed clean)"); wait; O1=$(cat $W/k4r)
ok "K4 erasure in progress: the recording waits and finds the document removed; the document is never released; the application is anonymized" "$O2 / $(echo "$O1" | grep -oE "A (deleted|redacted) document cannot be released") / $(st $D) / $(q "select (anonymized_at is not null and submitted_email is null)::text from public.careers_applications where id='$A'")" "document_removed / A redacted document cannot be released / passed|clean|f|t / true"
# K4b: the release is first, the erasure follows: the erasure itself is unaffected by Migration D.
set -- $(new); D=$1; A=$2; q "$(rc $D passed clean)" >/dev/null
( $P -c "$S begin; $REL where id='$D'; select pg_sleep(1.2); commit;" >/dev/null 2>&1 ) & sleep 0.3
O=$($P -c "$S begin; insert into public.careers_erasure_log(application_id,scope,reason) values('$A','anonymized','retention'); update public.careers_application_documents set deleted_at=now() where id='$D'; update public.careers_applications set status='withdrawn', anonymized_at=now() where id='$A'; commit; select 'COMMIT';" 2>&1 | tail -1); wait
ok "K4b release first, erasure second: the erasure waits and completes; the released document is marked deleted, its results untouched" "$O / $(st $D)" "COMMIT / passed|clean|t|t"
# K5: the reuse period is judged at the real time AFTER the lock wait (period shortened to 2 seconds here).
$P -c "do \$\$ declare f oid; begin foreach f in array array['public.careers_guard_document()'::regprocedure::oid, 'public.careers_record_document_checks(uuid,text,text,text,text,text)'::regprocedure::oid] loop execute replace(pg_get_functiondef(f), 'interval ''24 hours''', 'interval ''2 seconds'''); end loop; end \$\$" >/dev/null
set -- $(new); D=$1; q "$(rc $D passed clean)" >/dev/null
( $P -c "$S begin; select 1 from public.careers_application_documents where id='$D' for update; select pg_sleep(2.6); commit;" >/dev/null 2>&1 ) & sleep 0.3
OUT=$($P -c "$S begin; select (clock_timestamp() - (select inspected_at from public.careers_application_documents where id='$D') < interval '2 seconds')::text; $REL where id='$D'; commit;" 2>&1); wait
ok "K5 [period 2 s] a release that started while the pair was fresh, then waited past the period for a lock, is refused" "$(echo "$OUT" | head -1) $(echo "$OUT" | grep -o 'too old to release') $(st $D)" "true too old to release passed|clean|f|f"
set -- $(new); D=$1; q "$(rc $D passed clean)" >/dev/null
( $P -c "$S begin; select 1 from public.careers_application_documents where id='$D' for update; select pg_sleep(2.6); commit;" >/dev/null 2>&1 ) & sleep 0.3
OUT=$(q "$(rc $D error error)"); wait
ok "K5b [period 2 s] an incomplete recording that waited past the period withdraws the expired pair" "$OUT $(st $D)" "pending failed false pending|failed|f|f"
set -- $(new); D=$1; q "$(rc $D passed clean)" >/dev/null; sleep 2.3
q "$(rc $D passed clean)" >$W/a 2>&1 & q "$(rc $D passed clean)" >$W/b 2>&1 & wait
ok "K5c [period 2 s] two fresh inspections of an expired pair at once: one pair, withdrawn and stored exactly once" "$(cat $W/a) / $(cat $W/b) / $(q "select string_agg(event_type, ',' order by event_type) from public.careers_application_events e join public.careers_application_documents d on d.application_id=e.application_id where d.id='$D' and event_type like 'document_%'")" "passed clean true / passed clean true / document_inspection_passed,document_inspection_passed,document_inspection_pending,document_received,document_scan_clean,document_scan_clean,document_scan_pending"
echo; echo "$PASS passed, $FAIL failed"; rm -rf $W; [ $FAIL = 0 ]
