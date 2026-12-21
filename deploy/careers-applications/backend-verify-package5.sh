#!/usr/bin/env bash
# Non-mutating checks of the deployed Package 5 endpoints. No credential is used or needed; nothing is written.
#   bash backend-verify-package5.sh [site origin, default https://sync-talent.io]
set -uo pipefail
BASE="https://whshftshatlasonqjsxe.supabase.co/functions/v1"; SITE="${1:-https://sync-talent.io}"; PASSED=0; FAILED=0
code() { curl -s -o /dev/null -m 30 -w '%{http_code}' "$@"; }
want() { local got; got="$(code "${@:3}")"; if [[ "$got" == "$1" ]]; then PASSED=$((PASSED+1)); echo "PASS  $2: $got"; else FAILED=$((FAILED+1)); echo "FAIL  $2: $got (expected $1)"; fi; }
J=(-H 'Content-Type: application/json'); O=(-H "Origin: $SITE")
echo "== careers-staff: nothing without a staff session"
want 403 "origin that is not the site"      -X POST "${J[@]}" -H 'Origin: https://example.invalid' -d '{"action":"grant"}' "$BASE/careers-staff"
want 401 "no session"                       -X POST "${J[@]}" "${O[@]}" -d '{"action":"grant","document_id":"00000000-0000-4000-8000-000000000000"}' "$BASE/careers-staff"
want 401 "session that is not a real one"   -X POST "${J[@]}" "${O[@]}" -H 'Authorization: Bearer [REDACTED]' -d '{"action":"erase"}' "$BASE/careers-staff"
want 405 "GET"                              "${O[@]}" "$BASE/careers-staff"
want 204 "preflight from the site"          -X OPTIONS "${O[@]}" -H 'Access-Control-Request-Method: POST' "$BASE/careers-staff"
echo "== careers-scanner and careers-housekeeping: unchanged refusals"
want 404 "scanner maintenance trigger without identity" -X POST "${J[@]}" -d '{"action":"maintain"}' "$BASE/careers-scanner"
want 404 "housekeeping without its secret"  -X POST "${J[@]}" -d '{"task":"due"}' "$BASE/careers-housekeeping"
want 404 "restore without its secret"       -X POST "${J[@]}" -d '{"task":"backup_restore","document_id":"00000000-0000-4000-8000-000000000000"}' "$BASE/careers-housekeeping"
echo "== careers-apply: the form stays unavailable while native applications are off"
got="$(curl -s -m 30 -X POST "${J[@]}" "${O[@]}" -d '{"action":"context","slug":"no-such-vacancy","language":"en"}' "$BASE/careers-apply")"
if [[ "$got" == *'"accepting":false'* && "$got" != *turnstile_site_key* ]]; then PASSED=$((PASSED+1)); echo "PASS  context: not accepting, no key handed out"; else FAILED=$((FAILED+1)); echo "FAIL  context: $got"; fi
want 403 "apply from an origin that is not the site" -X POST "${J[@]}" -H 'Origin: https://example.invalid' -d '{}' "$BASE/careers-apply"
printf '\n%s passed, %s failed\n' "$PASSED" "$FAILED"; [[ "$FAILED" == 0 ]]
