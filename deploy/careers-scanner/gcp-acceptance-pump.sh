#!/usr/bin/env bash
# PACKAGE 6: triggers the scanner repeatedly during the hosted acceptance run, then reports cold start, run times and
# container memory. Run in Cloud Shell while Lovable runs "acceptance.ts run". NOT AUTHORIZED until Elias approves Package 6.
#   bash gcp-acceptance-pump.sh [ROUNDS, default 50] [SECONDS BETWEEN TRIGGERS, default 45]     about 40 minutes by default
#   bash gcp-acceptance-pump.sh finalize                                                        only remove the temporary job
# The production Scheduler job is never resumed, run or changed: it must be PAUSED before and is checked after.
# The triggers go through ONE temporary job with the trigger identity (created ENABLED, schedule about six months away,
# no retries), deleted on every exit path. Stop early at any time with Ctrl+C: the cleanup still runs.
. "$(dirname "$0")/lib.sh"; guard
URL="$(service_url)"; [[ "$URL" == https://*.run.app ]] || die "the service is not deployed"
L=(--location "$REGION"); R=(--region "$REGION"); TEMP="careers-scanner-acceptance"
state() { gcloud scheduler jobs describe "$1" "${P[@]}" "${L[@]}" --format='value(state)' 2>/dev/null; }
nap() { sleep "${ATLAS_TEST_NAP:-$1}"; }
logs() { gcloud logging read "resource.type=\"cloud_run_revision\" AND resource.labels.service_name=\"$SERVICE\" AND $1" "${P[@]}" --limit "${2:-200}" --format=json 2>/dev/null; }
cleanup() {
  trap - EXIT INT TERM; say "Cleanup"
  if exists gcloud scheduler jobs describe "$TEMP" "${P[@]}" "${L[@]}"; then gcloud scheduler jobs delete "$TEMP" "${P[@]}" "${L[@]}" --quiet >/dev/null 2>&1; fi
  exists gcloud scheduler jobs describe "$TEMP" "${P[@]}" "${L[@]}" && fail "the temporary job $TEMP still exists; rerun: bash gcp-acceptance-pump.sh finalize" || pass "no temporary Scheduler job exists"
  [[ "$(state "$JOB")" == "PAUSED" ]] && pass "production job $JOB is PAUSED" || fail "production job $JOB is not PAUSED; pause it: gcloud scheduler jobs pause $JOB --location $REGION --project $PROJECT_ID"
  printf '\n%s passed, %s failed\n' "$PASSED" "$FAILED"; [[ "$FAILED" == 0 ]]
}
if [[ "${1:-}" == "finalize" ]]; then cleanup; exit $?; fi
ROUNDS="${1:-50}"; GAP="${2:-45}"; [[ "$ROUNDS" =~ ^[0-9]+$ && "$GAP" =~ ^[0-9]+$ && "$ROUNDS" -ge 1 && "$ROUNDS" -le 200 ]] || die "usage: bash gcp-acceptance-pump.sh [ROUNDS 1-200] [SECONDS]"
say "The production Scheduler job is paused and stays paused"
[[ "$(state "$JOB")" == "PAUSED" ]] && pass "production job $JOB is PAUSED" || die "production job $JOB is not PAUSED"
grep -q SCANNER_QUALIFY <<<"$(gcloud run services describe "$SERVICE" "${P[@]}" "${R[@]}" --format='value(spec.template.spec.containers[0].env)' 2>/dev/null)" && die "qualification mode is on; run: bash gcp-qualify.sh finalize"
trap 'cleanup; exit $?' EXIT; trap 'printf "\nInterrupted.\n"; exit 130' INT TERM
MONTH=$(( (10#$(date -u +%m) + 5) % 12 + 1 ))
if exists gcloud scheduler jobs describe "$TEMP" "${P[@]}" "${L[@]}"; then gcloud scheduler jobs delete "$TEMP" "${P[@]}" "${L[@]}" --quiet >/dev/null 2>&1; fi
gcloud scheduler jobs create http "$TEMP" "${P[@]}" "${L[@]}" --schedule "0 0 1 $MONTH *" --time-zone "Etc/UTC" --uri "$URL/v1/run" --http-method POST \
  --oidc-service-account-email "$TRIGGER" --oidc-token-audience "$URL" --attempt-deadline 600s --max-retry-attempts 0 --description "Temporary: hosted acceptance run. Safe to delete." >/dev/null \
  && [[ "$(state "$TEMP")" == "ENABLED" ]] && pass "temporary job $TEMP is ENABLED (no retries)" || { fail "the temporary job could not be created"; exit 1; }
SINCE="$(date -u +%Y-%m-%dT%H:%M:%SZ)"; F="jsonPayload.event=\"run_finished\" AND timestamp>=\"$SINCE\""
say "Triggering the scanner $ROUNDS times, one run at a time (a run that has not finished is waited for, never doubled)"
DONE=0
for i in $(seq 1 "$ROUNDS"); do
  gcloud scheduler jobs run "$TEMP" "${P[@]}" "${L[@]}" >/dev/null || { fail "trigger $i failed"; break; }
  for w in $(seq 1 60); do nap 10; N="$(logs "$F" 500 | python3 -c 'import json,sys
try: print(len(json.load(sys.stdin)))
except Exception: print(0)')"; [[ "$N" -ge "$i" ]] && break; done
  [[ "${N:-0}" -ge "$i" ]] || { fail "run $i did not finish within 10 minutes"; break; }
  DONE=$i; printf '  run %s of %s finished\n' "$i" "$ROUNDS"; [[ "$i" -lt "$ROUNDS" ]] && nap "$GAP"
done
[[ "$DONE" -ge 1 ]] && pass "$DONE runs finished" || fail "no run finished"
say "Measurements (for the acceptance report)"
logs "$F" 500 | python3 -c '
import json, sys
runs = [p for _, p in sorted((r["timestamp"], r["jsonPayload"]) for r in json.load(sys.stdin))]
total = lambda k: sum(p.get(k, 0) or 0 for p in runs)
busy = [p for p in runs if p.get("leased")]; idle = sorted(p.get("seconds", 0) for p in runs if not p.get("leased"))
print("  runs %d, with documents %d, documents leased %d, reported %d, unreported %d" % (len(runs), len(busy), total("leased"), total("reported"), total("unreported")))
if runs: print("  run seconds: first %s, longest %s, empty-queue median %s" % (runs[0].get("seconds"), max(p.get("seconds", 0) for p in runs), idle[len(idle) // 2] if idle else "n/a"))
bad = sorted({str(p.get("maintenance")) for p in runs if isinstance(p.get("maintenance"), str)})
if bad: print("  maintenance not completed in some runs: %s" % bad)
'
logs "httpRequest.requestUrl:\"/v1/run\" AND timestamp>=\"$SINCE\"" 500 | python3 -c '
import json, sys
rows = sorted((r["timestamp"], r.get("httpRequest", {})) for r in json.load(sys.stdin))
lat = [float(str(h.get("latency", "0s")).rstrip("s") or 0) for _, h in rows]
codes = sorted({str(h.get("status")) for _, h in rows})
if lat: print("  requests %d, status codes %s, first request (cold start included) %.1f s, longest %.1f s, total billed request time about %.0f s" % (len(lat), codes, lat[0], max(lat), sum(lat)))
'
logs "jsonPayload.event=\"engine_ready\" AND timestamp>=\"$SINCE\"" 50 | python3 -c '
import json, sys
rows = [r["jsonPayload"] for r in json.load(sys.stdin)]
for p in rows[:3]: print("  engine start: " + ", ".join("%s=%s" % (k, v) for k, v in p.items() if k not in ("event", "severity")))
'
# Container memory from Cloud Monitoring (highest reported utilisation of the 2 GiB limit in this window). Read-only.
TOKEN="$(gcloud auth print-access-token 2>/dev/null)"; END="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
curl -s -m 60 -G "https://monitoring.googleapis.com/v3/projects/$PROJECT_ID/timeSeries" -H "Authorization: Bearer $TOKEN" \
  --data-urlencode "filter=metric.type=\"run.googleapis.com/container/memory/utilizations\" AND resource.labels.service_name=\"$SERVICE\"" \
  --data-urlencode "interval.startTime=$SINCE" --data-urlencode "interval.endTime=$END" \
  --data-urlencode "aggregation.alignmentPeriod=60s" --data-urlencode "aggregation.perSeriesAligner=ALIGN_PERCENTILE_99" | python3 -c '
import json, sys
try: series = json.load(sys.stdin).get("timeSeries", [])
except Exception: series = None
if series is None: print("  container memory: NOT MEASURED (the Monitoring answer could not be read)")
else:
    vals = [p["value"].get("doubleValue", 0) for s in series for p in s.get("points", [])]
    print("  container memory: highest utilisation %.0f %% of the limit (about %.0f MiB of 2048), %d samples" % (max(vals) * 100, max(vals) * 2048, len(vals)) if vals else "  container memory: NOT MEASURED (no samples yet; Cloud Monitoring can lag a few minutes: read it in the console under Cloud Run > careers-scanner > Metrics)")
'
note "billed consumption appears in the billing report after up to 48 hours"
