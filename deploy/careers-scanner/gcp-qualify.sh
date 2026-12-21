#!/usr/bin/env bash
# Hosted qualification of the Atlas Careers Scanner. Synthetic input only; leases nothing; touches no candidate data.
# Temporary resource: one Scheduler job (created and deleted here). Ends by switching qualification mode off.
#   bash gcp-qualify.sh            run the qualification
#   bash gcp-qualify.sh finalize   only switch qualification mode off and remove the temporary job
. "$(dirname "$0")/lib.sh"; guard
URL="$(service_url)"; [[ "$URL" == https://*.run.app ]] || die "the service is not deployed"
L=(--location "$REGION")
finalize() {
  say "Finalize: qualification mode off, temporary job removed"
  exists gcloud scheduler jobs describe "$JOB_QUALIFY" "${P[@]}" "${L[@]}" && gcloud scheduler jobs delete "$JOB_QUALIFY" "${P[@]}" "${L[@]}" --quiet
  gcloud run services update "$SERVICE" "${P[@]}" --region "$REGION" --remove-env-vars SCANNER_QUALIFY --quiet >/dev/null || die "could not switch qualification mode off; rerun: bash gcp-qualify.sh finalize"
  ENVV="$(gcloud run services describe "$SERVICE" "${P[@]}" --region "$REGION" --format='value(spec.template.spec.containers[0].env)')"
  grep -q SCANNER_QUALIFY <<<"$ENVV" && fail "SCANNER_QUALIFY is still set" || pass "qualification mode is off"
  [[ "$(gcloud scheduler jobs describe "$JOB" "${P[@]}" "${L[@]}" --format='value(state)')" == "PAUSED" ]] && pass "Scheduler job $JOB is still PAUSED" || fail "Scheduler job $JOB is not paused"
  assert_private && pass "no public binding"; assert_keyless && pass "no key exists"
}
if [[ "${1:-}" == "finalize" ]]; then finalize; printf '\n%s passed, %s failed\n' "$PASSED" "$FAILED"; [[ "$FAILED" == 0 ]]; exit; fi
trap 'finalize; printf "\n%s passed, %s failed\n" "$PASSED" "$FAILED"; [[ "$FAILED" == 0 ]] || exit 1' EXIT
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

say "Q1 Cloud Run refuses callers that are not the trigger identity"
C="$(code -X POST "$URL/v1/run")"; [[ "$C" == 403 || "$C" == 401 ]] && pass "no credentials: $C" || fail "no credentials: $C (expected 403)"
C="$(code -X POST -H "Authorization: Bearer not-a-token" "$URL/v1/run")"; [[ "$C" == 401 || "$C" == 403 ]] && pass "invalid token: $C" || fail "invalid token: $C"
C="$(code -X POST -H "Authorization: Bearer $(gcloud auth print-identity-token 2>/dev/null)" "$URL/v1/qualify")"
note "the signed-in owner account calling the service directly: $C (403 = only the trigger identity may call it; 200 = the owner role also carries the invoke permission)"

say "Q2 Supabase refuses a real Google token of another identity, and callers without one"
C="$(code -X POST -H 'Content-Type: application/json' -H "X-Careers-Scanner-Identity: $(gcloud auth print-identity-token 2>/dev/null)" -d '{"action":"poll"}' "$BACKEND_URL")"
[[ "$C" == 404 ]] && pass "Google-signed token of the owner account: 404" || fail "Google-signed token of the owner account: $C (expected 404)"
C="$(code -X POST -H 'Content-Type: application/json' -d '{"action":"lease"}' "$BACKEND_URL")"; [[ "$C" == 404 ]] && pass "no identity: 404" || fail "no identity: $C (expected 404)"

say "Q3 Scheduler authentication and the qualification run (cold start, real signature update; up to 10 minutes)"
SINCE="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
exists gcloud scheduler jobs describe "$JOB_QUALIFY" "${P[@]}" "${L[@]}" || gcloud scheduler jobs create http "$JOB_QUALIFY" "${P[@]}" "${L[@]}" --schedule "$PARKED_SCHEDULE" --time-zone "Etc/UTC" \
  --uri "$URL/v1/qualify" --http-method POST --oidc-service-account-email "$TRIGGER" --oidc-token-audience "$URL" --attempt-deadline 630s --max-retry-attempts 0 --description "Temporary: scanner qualification" >/dev/null
gcloud scheduler jobs pause "$JOB_QUALIFY" "${P[@]}" "${L[@]}" >/dev/null
gcloud scheduler jobs run "$JOB_QUALIFY" "${P[@]}" "${L[@]}" >/dev/null || die "could not start the qualification job"
FILTER="resource.type=\"cloud_run_revision\" AND resource.labels.service_name=\"$SERVICE\" AND jsonPayload.event=\"qualification\" AND timestamp>=\"$SINCE\""
REPORT='[]'; for i in $(seq 1 40); do sleep 15; REPORT="$(gcloud logging read "$FILTER" "${P[@]}" --limit 1 --format=json 2>/dev/null)"; [[ "$REPORT" == "["*"{"* ]] && break; printf '.'; done; echo
if [[ "$REPORT" != "["*"{"* ]]; then fail "no qualification report within 10 minutes (the Scheduler call did not reach the service, or the run did not finish)"; else
  pass "the Scheduler's trigger identity reached the private service"
  mkdir -p "$HERE/out"; printf '%s' "$REPORT" > "$HERE/out/qualification-report.json"
  python3 -c "$SHOW_REPORT" <<<"$REPORT" && pass "qualification report: every check passed" || fail "qualification report: at least one check failed (see above)"
fi

say "Q4 Empty-queue runs through the real (paused) job: three forced runs, billed time from the platform's own request log"
SINCE2="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
for i in 1 2 3; do gcloud scheduler jobs run "$JOB" "${P[@]}" "${L[@]}" >/dev/null; sleep 20; done; sleep 20
gcloud logging read "resource.type=\"cloud_run_revision\" AND resource.labels.service_name=\"$SERVICE\" AND jsonPayload.event=\"run_finished\" AND timestamp>=\"$SINCE2\"" "${P[@]}" --limit 5 \
  --format='table[no-heading](timestamp,jsonPayload.seconds,jsonPayload.waiting,jsonPayload.engine,jsonPayload.error)' | sed 's/^/  run:      /'
gcloud logging read "resource.type=\"cloud_run_revision\" AND resource.labels.service_name=\"$SERVICE\" AND httpRequest.requestUrl:\"/v1/run\" AND timestamp>=\"$SINCE2\"" "${P[@]}" --limit 5 \
  --format='table[no-heading](timestamp,httpRequest.status,httpRequest.latency)' | sed 's/^/  request:  /'
note "a run with waiting=0 and engine=not_started is an empty poll; 'request' latency is what is billed"
# finalize runs on exit
