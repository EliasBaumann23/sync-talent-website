#!/usr/bin/env bash
# Non-mutating checks of the deployed Supabase endpoints. No credential is used or needed.
#   bash backend-verify.sh
. "$(dirname "$0")/lib.sh"; BASE="https://$SUPABASE_REF.supabase.co/functions/v1"
code() { curl -s -o /dev/null -m 30 -w '%{http_code}' "$@"; }
want() { local got; got="$(code "${@:3}")"; [[ "$got" == "$1" ]] && pass "$2: $got" || fail "$2: $got (expected $1)"; }
J=(-H 'Content-Type: application/json')
say "careers-scanner: everything without a verified Google identity is answered like a missing function"
want 404 "no identity"            -X POST "${J[@]}" -d '{"action":"poll"}' "$BASE/careers-scanner"
want 404 "identity that is not a token" -X POST "${J[@]}" -H 'X-Careers-Scanner-Identity: abc' -d '{"action":"lease"}' "$BASE/careers-scanner"
want 404 "unsigned token"         -X POST "${J[@]}" -H 'X-Careers-Scanner-Identity: eyJhbGciOiJub25lIn0.eyJzdWIiOiIxIn0.AA' -d '{"action":"lease"}' "$BASE/careers-scanner"
want 404 "token in the Authorization header only" -X POST "${J[@]}" -H 'Authorization: Bearer eyJhbGciOiJub25lIn0.eyJzdWIiOiIxIn0.AA' -d '{"action":"lease"}' "$BASE/careers-scanner"
want 404 "GET"                    "$BASE/careers-scanner"
want 404 "40 KB body, no identity" -X POST "${J[@]}" -d "{\"pad\":\"$(head -c 40000 /dev/zero | tr '\0' x)\"}" "$BASE/careers-scanner"
say "careers-housekeeping: closed without its secret; the inspection task no longer exists there"
want 404 "no secret" -X POST "${J[@]}" -d '{"task":"scan_retry"}' "$BASE/careers-housekeeping"
say "careers-apply and the public site data"
want 403 "request from an origin that is not the site" -X POST "${J[@]}" -H 'Origin: https://example.invalid' -d '{}' "$BASE/careers-apply"
printf '\n%s passed, %s failed\n' "$PASSED" "$FAILED"; [[ "$FAILED" == 0 ]]
