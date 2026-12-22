#!/usr/bin/env bash
# Runs the COMPLETE Package 6 acceptance sequence against the local simulation (never the hosted project):
# local database with all migrations + D + E, PostgREST, the staged functions, the real scanner worker, a real browser
# on the local dev server. Order is exactly the hosted order: prepare -> setup.sql -> run -> teardown.sql -> finish.
# With a scenario name as first argument it runs an INTERRUPTION test instead (see run_interruptions.sh): the run is
# cut at one point, the emergency stop is executed, containment is verified, and the documented clean-up is completed.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$HERE/../../.."; D=/tmp/careers-sql; ACC="$REPO/deploy/careers-applications/acceptance"
SECRET='local-test-secret-not-used-anywhere-else-0123456789'; W=${SCANNER_TEST_DIR:-/tmp/scanwork}; WORK=${ACCEPTANCE_DIR:-/tmp/atlas-acceptance-local}
read -r CLAMD FRESH < /tmp/clam-paths || { echo "ClamAV is not installed for the tests (services/careers-scanner/tests/run_local.sh)"; exit 2; }
rm -rf "$WORK"; mkdir -p "$WORK"; bash "$ACC/make_fixtures.sh" "$WORK/fixtures" >/dev/null || exit 2
bash "$REPO/tests/careers/bootstrap_local_db.sh" "$REPO/docs/careers/proposed-applications-migration-d.sql" "$REPO/docs/careers/proposed-applications-migration-e.sql" "$REPO/docs/careers/proposed-applications-migration-f.sql" >/dev/null 2>&1 || exit 2
P="psql -h $D -p 5499 -U postgres -Atq -v ON_ERROR_STOP=1"
# like hosted: one real external draft vacancy and one real staff member exist before the run
$P -c "insert into auth.users(id) values ('99999999-9999-4999-8999-999999999999'); insert into public.careers_admin_users(user_id, role, active) values ('99999999-9999-4999-8999-999999999999','admin',true); set role service_role; insert into public.careers_jobs(slug,title,application_method) values('existing-draft','Existing Draft','external')" || exit 2
psql -h $D -p 5499 -U supabase_admin -d postgres -Atq -v ON_ERROR_STOP=1 -c "alter table auth.users add column if not exists email text" || exit 2
pkill -f 'postgrest /tmp/careers-sql' 2>/dev/null; pkill -f 'acceptance/local-stack.ts' 2>/dev/null
printf 'db-uri = "postgres://postgres@/postgres?host=%s&port=5499"\ndb-schemas = "public"\ndb-anon-role = "anon"\ndb-pool = 30\njwt-secret = "%s"\nserver-host = "127.0.0.1"\nserver-port = 3999\n' "$D" "$SECRET" > $D/postgrest.conf
nix shell nixpkgs#postgrest -c postgrest $D/postgrest.conf > $D/postgrest.log 2>&1 & PG=$!
for i in $(seq 1 60); do curl -sf http://127.0.0.1:3999/ >/dev/null 2>&1 && break; sleep 0.5; done
HOSTED="https://whshftshatlasonqjsxe.supabase.co"
openssl req -x509 -newkey rsa:2048 -nodes -keyout "$WORK/tls.key" -out "$WORK/tls.crt" -days 2 -subj "/CN=whshftshatlasonqjsxe.supabase.co" >/dev/null 2>&1 || exit 2
( cd "$REPO" && JWT_SECRET="$SECRET" STACK_PUBLIC_BASE="$HOSTED" STACK_TLS_CERT="$WORK/tls.crt" STACK_TLS_KEY="$WORK/tls.key" SCANNER_DIR="$REPO/services/careers-scanner" SCANNER_SIGNATURES="$W/db" SCANNER_CLAMD="$CLAMD" SCANNER_FRESHCLAM="$FRESH" bun tests/careers/acceptance/local-stack.ts > "$WORK/stack.log" 2>&1 ) & ST=$!
trap 'kill $PG $ST 2>/dev/null; pkill -f "acceptance/local-stack.ts" 2>/dev/null; pkill -f "app.server" 2>/dev/null' EXIT
for i in $(seq 1 60); do curl -sf http://127.0.0.1:3998/__local/keys >/dev/null 2>&1 && break; sleep 0.5; done
KEYS="$(curl -sf http://127.0.0.1:3998/__local/keys)" || { echo "the local stack did not start"; cat "$WORK/stack.log"; exit 2; }
export ACCEPTANCE_TARGET=local ACCEPTANCE_DIR="$WORK" ACCEPTANCE_SITE="${ACCEPTANCE_SITE:-http://localhost:8080}" SUPABASE_URL=http://127.0.0.1:3998
export SUPABASE_SERVICE_ROLE_KEY="$(python3 -c 'import json,sys; print(json.load(sys.stdin)["service"])' <<<"$KEYS")" SUPABASE_PUBLISHABLE_KEY="$(python3 -c 'import json,sys; print(json.load(sys.stdin)["anon"])' <<<"$KEYS")"
export ACC_HOST_MAP="whshftshatlasonqjsxe.supabase.co=127.0.0.1:3997" ACC_STUB_VERIFICATION=1
# The local sign-in stand-in keeps e-mail addresses in memory; the setup script reads them from auth.users like on hosted.
sync_emails() { curl -sf -H "Authorization: Bearer $SUPABASE_SERVICE_ROLE_KEY" http://127.0.0.1:3998/auth/v1/admin/users | python3 -c 'import json,sys
for u in json.load(sys.stdin)["users"]: print("update auth.users set email=%s where id=%s;" % (repr(u["email"]), repr(u["id"])))' | $P >/dev/null; }
cd "$ACC"; RC=0; SC="${1:-}"
PA="psql -h $D -p 5499 -U postgres -Atq"
state() { $PA -c "select concat_ws(' ', 'switch='||public.careers_native_applications_enabled(), 'open='||(select count(*) from public.careers_jobs where left(slug,16)='acceptance-test-' and status in ('active','on_hold')), 'tempstaff='||(select count(*) from public.careers_admin_users r join auth.users u on u.id=r.user_id where r.active and u.email like 'atlas-acceptance-%'), 'fictional_live='||(select count(*) from public.careers_applications a join public.careers_jobs j on j.id=a.job_id where left(j.slug,16)='acceptance-test-' and a.anonymized_at is null), 'switchtext='||(select md5(prosrc) from pg_proc where proname='careers_native_applications_enabled'))"; }
if [ "${SC%%:*}" = byhand ]; then
  # ---- by-hand continuation: byhand | byhand:noc (the antivirus test document is never submitted) | byhand:resume (state file lost first)
  # A run is contained before any application (emergency stop), reopened with acceptance-reopen.sql, and continued
  # with ACCEPTANCE_BY_HAND=1 while a stand-in for the person submits the documents through the real form.
  ok() { if eval "$2"; then echo "OK    $1"; else echo "WRONG $1"; RC=1; fi; }
  bun acceptance.ts prepare >/dev/null || RC=1; sync_emails; $P -f acceptance-setup.sql >/dev/null || RC=1
  OUT=$($P -f acceptance-reopen.sql 2>&1); ok "reopen refused while the window is open" 'echo "$OUT" | grep -q "already switched on"'
  R=$($P -f acceptance-emergency-stop.sql 2>&1 | tail -n 1); ok "emergency stop: $R" 'echo "$R" | grep -q "^CONTAINED|f|0|0|0|"'
  bun acceptance.ts contained || RC=1
  if [ "$SC" = byhand:resume ]; then   # the work folder was lost overnight: passwords and baseline gone, checkpoint kept
    python3 -c 'import json,sys; s=json.load(open(sys.argv[1])); json.dump({"started":s["started"],"baseline":s["baseline"],"identities":{k:v["id"] for k,v in s["users"].items()},"results":s["results"]}, open(sys.argv[2],"w"))' "$WORK/state.json" "$WORK/checkpoint.json"
    OUT=$(ACCEPTANCE_CHECKPOINT="$WORK/checkpoint.json" bun acceptance.ts resume 2>&1); ok "resume refused while the state file exists" 'echo "$OUT" | grep -q "nothing to resume"'
    rm -f "$WORK/state.json"; echo "(state file deleted: passwords and baseline lost)"
    ACCEPTANCE_CHECKPOINT="$WORK/checkpoint.json" bun acceptance.ts resume || RC=1
    ok "resume: earlier results and baseline restored, three identities in the state file" '[ "$(python3 -c "import json,sys; s=json.load(open(sys.argv[1])); print(len(s[\"users\"]), bool(s[\"baseline\"]), sum(r[\"id\"] in (\"P01\",\"X01\") for r in s[\"results\"]))" "$WORK/state.json")" = "3 True 2" ]'
    ok "resume changed nothing else: still contained" 'state | grep -q "switch=false open=0 tempstaff=0"'
  fi
  echo "--- acceptance-reopen.sql"; $P -f acceptance-reopen.sql | tail -n 1 || RC=1
  ok "after reopen: switch on, the fictional vacancy open, two temporary staff active" 'state | grep -q "switch=true open=1 tempstaff=2"'
  ok "after reopen: nothing public, one real Admin untouched" '[ "$($PA -c "select concat_ws(chr(124), (select count(*) from public.careers_public_positions), (select active from public.careers_admin_users where user_id='"'"'99999999-9999-4999-8999-999999999999'"'"'))")" = "0|t" ]'
  ( sleep 25; for item in d:clean-2.pdf:0 a:clean-1.pdf:1 e:clean-3.pdf:0 b:active-content.pdf:0 c:antivirus-test.pdf:0; do IFS=: read -r K F FUT <<<"$item"
      [ "$SC" = byhand:noc ] && [ "$K" = c ] && continue
      ACC_SITE="$ACCEPTANCE_SITE" ACC_EMAIL=atlas-acceptance-admin@example.invalid ACC_PASSWORD="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["users"]["admin"]["password"])' "$WORK/state.json")" ACC_SLUG=acceptance-test-run-1 \
        ACC_PDF="$WORK/fixtures/$F" ACC_FIRST=Fictional ACC_LAST="By Hand $K" ACC_CANDIDATE_EMAIL="atlas.byhand.$K@example.invalid" ACC_FUTURE=$FUT python3 acceptance_browser.py >> "$WORK/byhand.log" 2>&1
    done ) & HAND=$!
  ACCEPTANCE_BY_HAND=1 ACCEPTANCE_BY_HAND_FIRST_MIN=6 ACCEPTANCE_BY_HAND_NEXT_MIN=${BYHAND_NEXT_MIN:-4} bun acceptance.ts run || RC=1
  wait $HAND; echo "--- submissions by the stand-in person:"; cut -c1-160 "$WORK/byhand.log"
  echo "--- acceptance-teardown.sql"; $P -f acceptance-teardown.sql | tail -n 1 || RC=1
  bun acceptance.ts finish || RC=1
  OUT=$($P -f acceptance-reopen.sql 2>&1); ok "reopen refused after the run (applications exist, vacancy archived)" 'echo "$OUT" | grep -q "ERROR"'
  ok "final state: $(state)" 'state | grep -q "switch=false open=0 tempstaff=0 fictional_live=0"'
  echo "SCENARIO $SC: $([ $RC = 0 ] && echo PASSED || echo FAILED)"
elif [ "$SC" = targeted ]; then
  ok() { if eval "$2"; then echo "OK    $1"; else echo "WRONG $1"; RC=1; fi; }
  # ---- targeted continuation (backup, file recovery, erasure records, antivirus, maintenance, email) after a finished run 1:
  # run 1 is reproduced without applications (identities, fictional notice, vacancy, teardown), then the targeted procedure.
  bun acceptance.ts baseline >/dev/null || RC=1; bun acceptance.ts prepare >/dev/null || RC=1; sync_emails; $P -f acceptance-setup.sql >/dev/null || RC=1
  bun acceptance.ts contain >/dev/null 2>&1; $P -f acceptance-teardown.sql >/dev/null || RC=1; bun acceptance.ts finish >/dev/null || RC=1
  ok "state after run 1: $(state)" 'state | grep -q "switch=false open=0 tempstaff=0 fictional_live=0"'
  export ACCEPTANCE_FIXTURES="$WORK/fixtures" ACCEPTANCE_DIR="$WORK/targeted" ACCEPTANCE_LOCAL_CRON_SECRET='local-cron-secret-0123456789abcdef0123456789'
  bun acceptance-targeted.ts baseline || RC=1
  OUT=$($P -f acceptance-targeted-open.sql 2>&1); ok "window opening refused before the temporary Admin exists" 'echo "$OUT" | grep -q "ERROR"'
  bun acceptance-targeted.ts prepare || RC=1; sync_emails; echo "--- acceptance-targeted-open.sql"; $P -f acceptance-targeted-open.sql || RC=1
  OUT=$($P -f acceptance-targeted-open.sql 2>&1); ok "a second window opening is refused" 'echo "$OUT" | grep -q "ERROR"'
  bun acceptance-targeted.ts run || RC=1
  echo "--- acceptance-teardown.sql"; $P -f acceptance-teardown.sql || RC=1
  bun acceptance-targeted.ts finish || RC=1
  ok "final state: $(state)" 'state | grep -q "switch=false open=0 tempstaff=0 fictional_live=0"'
  echo "SCENARIO $SC: $([ $RC = 0 ] && echo PASSED || echo FAILED)"
elif [ -z "$SC" ]; then
  bun acceptance.ts prepare || RC=1
  sync_emails; echo "--- acceptance-setup.sql"; $P -f acceptance-setup.sql || RC=1
  bun acceptance.ts run || RC=1
  echo "--- acceptance-teardown.sql"; $P -f acceptance-teardown.sql || RC=1
  bun acceptance.ts finish || RC=1
else
  # ---- interruption scenario: <name> = <phase>:<check id>:<kill|fail>[:option]
  IFS=: read -r PH ID MODE OPT <<<"$SC"; ok() { if eval "$2"; then echo "OK    $1"; else echo "WRONG $1"; RC=1; fi; }
  OFF=$(printf '\n SELECT false\n' | md5sum | cut -d' ' -f1)
  if [ "$PH" = prepare ]; then ACCEPTANCE_ABORT_AFTER=$ID ACCEPTANCE_ABORT_MODE=$MODE bun acceptance.ts prepare; A=$?
  else bun acceptance.ts prepare >/dev/null || RC=1; sync_emails; $P -f acceptance-setup.sql >/dev/null || RC=1
    ACCEPTANCE_ABORT_AFTER=$ID ACCEPTANCE_ABORT_MODE=$MODE bun acceptance.ts run | grep -E "SIMULATED|RUN STOPPED|CONTAINMENT|STILL SWITCHED|FAIL "; A=${PIPESTATUS[0]}; fi
  ok "the run ended abnormally at $ID (exit $A)" '[ "$A" != 0 ]'
  sync_emails; BEFORE="$(state)"; echo "state after the interruption: $BEFORE"
  if [ "$PH" != prepare ]; then ok "exposure before the stop: native applications still switched on" 'echo "$BEFORE" | grep -q "switch=true"'; fi
  if [ "$MODE" = fail ]; then ok "the script contained by itself: vacancy closed, temporary staff deactivated" 'echo "$BEFORE" | grep -q "open=0 tempstaff=0"'; fi
  [ "$OPT" = nostate ] && rm -f "$WORK/state.json" && echo "(state file deleted: passwords and baseline lost)"
  if [ "$OPT" = teardownfirst ]; then
    echo "--- acceptance-teardown.sql run too early (fictional applications not erased)"; OUT=$($P -f acceptance-teardown.sql 2>&1); ok "teardown part 2 refused" 'echo "$OUT" | grep -q "not anonymized yet\|not deleted yet"'
    ok "teardown part 1 contained all the same" 'state | grep -q "switch=false open=0 tempstaff=0"'
  fi
  if [ "$OPT" = blocked ]; then   # a step of the stop cannot finish: another session holds the vacancy row
    ( $PA -c "begin; select 1 from public.careers_jobs where slug='acceptance-test-run-1' for update; select pg_sleep(14); commit" >/dev/null 2>&1 & )
    sleep 1; OUT=$($P -f acceptance-emergency-stop.sql 2>&1); ok "stop with a blocked step: reported NOT CONTAINED, with a warning" 'echo "$OUT" | grep -q "NOT CONTAINED" && echo "$OUT" | grep -q "step 2"'
    ok "stop with a blocked step: native applications are off all the same" 'state | grep -q "switch=false"'
    X=$(bun acceptance.ts contained 2>&1); ok "nothing can be submitted although the vacancy row is still open" 'echo "$X" | grep -q "PASS   X02"'
    sleep 14
  fi
  echo "--- acceptance-emergency-stop.sql"; R1=$($P -f acceptance-emergency-stop.sql 2>&1 | tail -n 1); R2=$($P -f acceptance-emergency-stop.sql 2>&1 | tail -n 1)
  ok "emergency stop: CONTAINED ($R1)" 'echo "$R1" | grep -q "^CONTAINED|f|0|0|0|"'; ok "emergency stop repeated: same result" '[ "$R1" = "$R2" ]'
  ok "switch function text is the Migration B text, byte for byte" 'state | grep -q "switchtext=$OFF"'
  bun acceptance.ts contained || RC=1
  ok "the real Admin registration is untouched" '[ "$($PA -c "select active from public.careers_admin_users where user_id='"'"'99999999-9999-4999-8999-999999999999'"'"'")" = t ]'
  # ---- documented clean-up
  if [ "$($PA -c "select count(*) from public.careers_admin_users r join auth.users u on u.id=r.user_id where u.email='atlas-acceptance-admin@example.invalid'")" = 1 ]; then
    echo "--- acceptance-recover.sql"; $P -f acceptance-recover.sql >/dev/null || RC=1
    ok "after recover: only the temporary Admin is active again; switch still off" 'state | grep -q "switch=false open=0 tempstaff=1"'
    bun acceptance.ts cleanup || RC=1
  fi
  echo "--- acceptance-teardown.sql"; $P -f acceptance-teardown.sql >/dev/null || RC=1
  bun acceptance.ts finish || RC=1
  END="$(state)"; ok "final state: $END" 'echo "$END" | grep -q "switch=false open=0 tempstaff=0 fictional_live=0 switchtext=$OFF"'
  ok "no temporary registration or identity left; fictional vacancy archived or never created" '[ "$($PA -c "select concat_ws(chr(124), (select count(*) from public.careers_admin_users), (select count(*) from auth.users), (select count(*) from public.careers_jobs where left(slug,16)='"'"'acceptance-test-'"'"' and status <> '"'"'archived'"'"'), (select count(*) from public.careers_public_positions))")" = "1|1|0|0" ]'
  ok "no file left in either bucket" '[ "$(curl -sf http://127.0.0.1:3998/__local/state | python3 -c "import json,sys; print(len(json.load(sys.stdin)[\"objects\"]))")" = 0 ]'
  echo "SCENARIO $SC: $([ $RC = 0 ] && echo PASSED || echo FAILED)"
fi
echo "--- local stand-ins: $(curl -sf http://127.0.0.1:3998/__local/state | python3 -c 'import json,sys; s=json.load(sys.stdin); print("stored files", len(s["objects"]), "| emails handed to the stand-in", len(s["sent"]), "| backup objects", len(s["backup"]), "| real worker", s["worker"])')"
exit $RC
