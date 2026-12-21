#!/usr/bin/env bash
# Hosted qualification of the Atlas Careers Scanner. Synthetic input only; leases nothing; touches no candidate data.
# Revision 3.3 of this script (the only file changed since package 3.2).
#   bash gcp-qualify.sh            run the qualification
#   bash gcp-qualify.sh finalize   only switch qualification mode off and remove the temporary jobs
# The production Scheduler job is never resumed, run or changed here: it must be PAUSED before, and is checked after.
# Cloud Scheduler only runs a job on demand while it is ENABLED, so the manual triggers go through two TEMPORARY jobs
# with the same trigger identity. Each is created fresh, enabled, with no retries and a schedule about six months
# away, triggered by hand, and deleted on every exit path.
# VERDICT: "QUALIFIED" is printed only when every mandatory check below was reached and passed. A check that was not
# reached (abort, interruption) counts as NOT RUN and the verdict is NOT QUALIFIED with exit code 1.
. "$(dirname "$0")/lib.sh"; guard
URL="$(service_url)"; [[ "$URL" == https://*.run.app ]] || die "the service is not deployed"
L=(--location "$REGION"); R=(--region "$REGION"); JOB_RUNS="${JOB_QUALIFY}-run"
MANDATORY=(prod-paused-before q1-no-credentials q1-invalid-token q2-other-identity q2-no-identity q3-mode-on q3-job-enabled
  q3-triggered q3-report q3-single-run q3-checks q4-job-enabled q4-three-runs mode-off temp-jobs-removed prod-paused-after
  no-public-binding no-keys)
declare -A RESULT=()
ok()  { RESULT[$1]=pass; pass "[$1] $2"; }
bad() { RESULT[$1]=fail; fail "[$1] $2"; }
nap() { sleep "${ATLAS_TEST_NAP:-$1}"; }
state() { gcloud scheduler jobs describe "$1" "${P[@]}" "${L[@]}" --format='value(state)' 2>/dev/null; }
mode()  { gcloud run services describe "$SERVICE" "${P[@]}" "${R[@]}" --format='value(spec.template.spec.containers[0].env)' 2>/dev/null; }
count() { python3 -c 'import json,sys
try: print(len(json.load(sys.stdin)))
except Exception: print(0)'; }
logs()  { gcloud logging read "resource.type=\"cloud_run_revision\" AND resource.labels.service_name=\"$SERVICE\" AND $1" "${P[@]}" --limit "${2:-10}" --format=json 2>/dev/null; }
# A temporary job: removed first if one is left over, created ENABLED, far-away schedule, no retries. $1 name, $2 path, $3 deadline
MONTH=$(( (10#$(date -u +%m) + 5) % 12 + 1 )); FAR_SCHEDULE="0 0 1 $MONTH *"
temp_job() {
  if exists gcloud scheduler jobs describe "$1" "${P[@]}" "${L[@]}"; then gcloud scheduler jobs delete "$1" "${P[@]}" "${L[@]}" --quiet >/dev/null 2>&1; fi
  gcloud scheduler jobs create http "$1" "${P[@]}" "${L[@]}" --schedule "$FAR_SCHEDULE" --time-zone "Etc/UTC" --uri "$URL$2" --http-method POST \
    --oidc-service-account-email "$TRIGGER" --oidc-token-audience "$URL" --attempt-deadline "$3" --max-retry-attempts 0 \
    --description "Temporary: scanner qualification. Safe to delete." >/dev/null || return 1
  [[ "$(state "$1")" == "ENABLED" ]]
}
finalize() {
  trap - EXIT INT TERM; local j left=0 policy sa keys n=0
  say "Cleanup: temporary jobs removed, qualification mode off, production job still paused"
  for j in "$JOB_QUALIFY" "$JOB_RUNS"; do
    if exists gcloud scheduler jobs describe "$j" "${P[@]}" "${L[@]}"; then gcloud scheduler jobs delete "$j" "${P[@]}" "${L[@]}" --quiet >/dev/null 2>&1; fi
    exists gcloud scheduler jobs describe "$j" "${P[@]}" "${L[@]}" && left=1
  done
  [[ $left == 0 ]] && ok temp-jobs-removed "no temporary Scheduler job exists" || bad temp-jobs-removed "a temporary job still exists; rerun: bash gcp-qualify.sh finalize"
  gcloud run services update "$SERVICE" "${P[@]}" "${R[@]}" --remove-env-vars SCANNER_QUALIFY --quiet >/dev/null 2>&1
  ENVV="$(mode)" && ! grep -q SCANNER_QUALIFY <<<"$ENVV" && [[ -n "$ENVV" ]] && ok mode-off "qualification mode is off" || bad mode-off "qualification mode could not be confirmed off; rerun: bash gcp-qualify.sh finalize"
  [[ "$(state "$JOB")" == "PAUSED" ]] && ok prod-paused-after "production job $JOB is PAUSED" || bad prod-paused-after "production job $JOB is not PAUSED; pause it: gcloud scheduler jobs pause $JOB --location $REGION --project $PROJECT_ID"
  if policy="$(gcloud run services get-iam-policy "$SERVICE" "${P[@]}" "${R[@]}" --format=json 2>/dev/null)" && ! grep -Eq 'allUsers|allAuthenticatedUsers' <<<"$policy"; then ok no-public-binding "the service has no public binding"; else bad no-public-binding "public binding present, or the policy could not be read"; fi
  for sa in "$RUNTIME" "$TRIGGER" "$BUILD"; do
    keys="$(gcloud iam service-accounts keys list --iam-account "$sa" "${P[@]}" --managed-by=user --format='value(name)' 2>/dev/null)" || { n=-1; break; }
    [[ -z "$keys" ]] || n=$((n + 1))
  done
  [[ $n == 0 ]] && ok no-keys "no service account key exists" || bad no-keys "a service account key exists, or the keys could not be listed"
}
verdict() {
  local id missing=() failed=()
  for id in "$@"; do case "${RESULT[$id]:-}" in pass) ;; fail) failed+=("$id") ;; *) missing+=("$id") ;; esac; done
  printf '\n%s passed, %s failed, %s mandatory not run\n' "$PASSED" "$FAILED" "${#missing[@]}"
  [[ ${#failed[@]} == 0 ]] || printf 'FAILED:   %s\n' "${failed[*]}"
  [[ ${#missing[@]} == 0 ]] || printf 'NOT RUN:  %s\n' "${missing[*]}"
  if [[ ${#failed[@]} == 0 && ${#missing[@]} == 0 && "$FAILED" == 0 ]]; then printf 'VERDICT:  %s\n' "$VERDICT_OK"; return 0; fi
  printf 'VERDICT:  %s\n' "$VERDICT_BAD"; return 1
}
if [[ "${1:-}" == "finalize" ]]; then
  VERDICT_OK="CLEANUP COMPLETE (this is not a qualification result)"; VERDICT_BAD="CLEANUP INCOMPLETE"
  finalize; verdict temp-jobs-removed mode-off prod-paused-after no-public-binding no-keys; exit $?
fi
VERDICT_OK="QUALIFIED"; VERDICT_BAD="NOT QUALIFIED (run again after the cause is corrected; cleanup results are listed above)"
finish() { finalize; verdict "${MANDATORY[@]}"; exit $?; }
trap finish EXIT; trap 'printf "\nInterrupted.\n"; exit 130' INT TERM
stop() { printf '\nSTOPPED: %s\n' "$*"; exit 1; }
read -r -d '' SHOW_REPORT <<'PY' || true
import json, sys
r = json.load(sys.stdin)[0]['jsonPayload']; ok = True
for name, c in r['checks'].items():
    good = c.get('ok', True); ok = ok and good
    print(('  ok    ' if good else '  FAIL  ') + name + ': ' + ', '.join(f'{k}={v}' for k, v in c.items() if k != 'ok'))
print(f"  total {r.get('seconds')} s")
sys.exit(0 if ok and r.get('ok') else 1)
PY
code() { curl -s -o /dev/null -m 60 -w '%{http_code}' "$@"; }

say "Q0 The production Scheduler job is paused and stays paused"
[[ "$(state "$JOB")" == "PAUSED" ]] && ok prod-paused-before "production job $JOB is PAUSED" || { bad prod-paused-before "production job $JOB is not PAUSED"; stop "the production job must be paused before qualification"; }

say "Q1 Cloud Run refuses callers without a Google identity that may invoke it"
C="$(code -X POST "$URL/v1/run")"; [[ "$C" == 403 || "$C" == 401 ]] && ok q1-no-credentials "no credentials: $C" || bad q1-no-credentials "no credentials: $C (expected 403)"
C="$(code -X POST -H "Authorization: Bearer not-a-token" "$URL/v1/run")"; [[ "$C" == 401 || "$C" == 403 ]] && ok q1-invalid-token "invalid token: $C" || bad q1-invalid-token "invalid token: $C"
# Harmless probe of a path the service does not have: 404 = the platform let the caller through, 403 = it did not.
C="$(code -X POST -H "Authorization: Bearer $(gcloud auth print-identity-token 2>/dev/null)" "$URL/v1/owner-probe")"
case "$C" in
  403|401) note "the signed-in account cannot invoke the service directly ($C)" ;;
  *) note "KNOWN EXCEPTION ($C): the signed-in account can invoke the private service directly. The project Owner role includes"
     note "  run.routes.invoke; no IAM binding is changed here. The trigger-only model therefore reads: the trigger identity AND"
     note "  project Owners/Editors. This gives no access to CVs: Supabase accepts only the scanner's runtime identity (Q2)." ;;
esac

say "Q2 Supabase refuses a real Google token of another identity, and callers without one"
C="$(code -X POST -H 'Content-Type: application/json' -H "X-Careers-Scanner-Identity: $(gcloud auth print-identity-token 2>/dev/null)" -d '{"action":"poll"}' "$BACKEND_URL")"
[[ "$C" == 404 ]] && ok q2-other-identity "Google-signed token of the owner account: 404" || bad q2-other-identity "Google-signed token of the owner account: $C (expected 404)"
C="$(code -X POST -H 'Content-Type: application/json' -d '{"action":"lease"}' "$BACKEND_URL")"; [[ "$C" == 404 ]] && ok q2-no-identity "no identity: 404" || bad q2-no-identity "no identity: $C (expected 404)"

say "Q3 Qualification run through a temporary, enabled Scheduler job (cold start, real signature update; up to 10 minutes)"
gcloud run services update "$SERVICE" "${P[@]}" "${R[@]}" --update-env-vars SCANNER_QUALIFY=1 --quiet >/dev/null 2>&1
grep -q 'SCANNER_QUALIFY' <<<"$(mode)" && ok q3-mode-on "qualification mode is on" || { bad q3-mode-on "qualification mode could not be switched on"; stop "qualification mode is not on"; }
temp_job "$JOB_QUALIFY" /v1/qualify 630s && ok q3-job-enabled "temporary job $JOB_QUALIFY is ENABLED (schedule '$FAR_SCHEDULE', no retries)" || { bad q3-job-enabled "temporary job $JOB_QUALIFY could not be created ENABLED"; stop "no temporary job"; }
SINCE="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
gcloud scheduler jobs run "$JOB_QUALIFY" "${P[@]}" "${L[@]}" >/dev/null && ok q3-triggered "triggered once by hand" || { bad q3-triggered "the temporary job could not be triggered"; stop "trigger failed"; }
Q="jsonPayload.event=\"qualification\" AND timestamp>=\"$SINCE\""
REPORT='[]'; for i in $(seq 1 40); do nap 15; REPORT="$(logs "$Q" 5)"; [[ "$(count <<<"$REPORT")" -ge 1 ]] && break; printf '.'; done; echo
N="$(count <<<"$REPORT")"
if [[ "$N" -lt 1 ]]; then bad q3-report "no qualification report within 10 minutes (the Scheduler call did not reach the service, or the run did not finish)"; stop "no report"; fi
ok q3-report "the Scheduler's trigger identity reached the private service and the run reported"
gcloud scheduler jobs delete "$JOB_QUALIFY" "${P[@]}" "${L[@]}" --quiet >/dev/null 2>&1
nap 20; N="$(logs "$Q" 5 | count)"; [[ "$N" == 1 ]] && ok q3-single-run "exactly one qualification run" || bad q3-single-run "$N qualification runs were logged (expected 1)"
mkdir -p "$HERE/out"; printf '%s' "$REPORT" > "$HERE/out/qualification-report.json"
python3 -c "$SHOW_REPORT" <<<"$REPORT" && ok q3-checks "qualification report: every check passed" || bad q3-checks "qualification report: at least one check failed (see above)"

say "Q4 Empty-queue runs: three single triggers of a temporary job on /v1/run (the production job is not used)"
temp_job "$JOB_RUNS" /v1/run 600s && ok q4-job-enabled "temporary job $JOB_RUNS is ENABLED" || { bad q4-job-enabled "temporary job $JOB_RUNS could not be created ENABLED"; stop "no temporary job"; }
SINCE2="$(date -u +%Y-%m-%dT%H:%M:%SZ)"; F="jsonPayload.event=\"run_finished\" AND timestamp>=\"$SINCE2\""; DONE=0
for i in 1 2 3; do
  gcloud scheduler jobs run "$JOB_RUNS" "${P[@]}" "${L[@]}" >/dev/null || break
  for w in $(seq 1 12); do nap 10; DONE="$(logs "$F" 10 | count)"; [[ "$DONE" -ge "$i" ]] && break; done   # the next run starts only when this one has finished
  [[ "$DONE" -ge "$i" ]] || break
done
[[ "$DONE" == 3 ]] && ok q4-three-runs "three runs triggered one after another, three finished" || bad q4-three-runs "$DONE of 3 runs finished"
gcloud logging read "resource.type=\"cloud_run_revision\" AND resource.labels.service_name=\"$SERVICE\" AND $F" "${P[@]}" --limit 5 \
  --format='table[no-heading](timestamp,jsonPayload.seconds,jsonPayload.waiting,jsonPayload.engine,jsonPayload.error)' | sed 's/^/  run:      /'
gcloud logging read "resource.type=\"cloud_run_revision\" AND resource.labels.service_name=\"$SERVICE\" AND httpRequest.requestUrl:\"/v1/run\" AND timestamp>=\"$SINCE2\"" "${P[@]}" --limit 5 \
  --format='table[no-heading](timestamp,httpRequest.status,httpRequest.latency)' | sed 's/^/  request:  /'
note "a run with waiting=0 and engine=not_started is an empty poll; 'request' latency is what is billed"
# cleanup and the verdict run on exit
