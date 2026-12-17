#!/usr/bin/env bash
# Runs the Migration B rehearsal against the ISOLATED local database only (never the connected project).
# Usage: run_local.sh [lf|crlf]   -- crlf converts the whole script to CR+LF line endings first, as a SQL editor paste may.
set -euo pipefail; HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$HERE/../../.."; MODE="${1:-lf}"
bash "$REPO/tests/careers/bootstrap_local_db.sh" >/dev/null 2>&1
P="psql -h /tmp/careers-sql -p 5499 -U postgres -Atq"
IDS=(6e1ae108-2980-44f1-a777-bddd8918cf6f 33f944e5-6929-4574-94fe-cd1d1b7a928d a9d050d6-a4e5-4a72-a189-c0ea300fb7fb 04b1f76f-be03-427f-8d78-8f572617e473)
for i in "${IDS[@]}"; do $P -c "insert into auth.users values ('$i')"; done
# one pre-existing fictional draft without an address, like the single vacancy on hosted
$P -c "set role service_role; insert into public.careers_jobs(slug,title) values('existing-draft','Existing Draft')"
FPRE=$($P -f "$REPO/docs/careers/migration-b-fingerprint.sql" | cut -d'|' -f1)
"$HERE/build.sh" "${IDS[@]}" "$FPRE" > /tmp/rehearsal_b.sql
[ "$MODE" = crlf ] && sed -i 's/$/\r/' /tmp/rehearsal_b.sql
echo "pre fingerprint: $FPRE"
$P -f /tmp/rehearsal_b.sql 2>&1 | grep -E "REHEARSAL|ERROR" | sed 's/ ## /\n## /g' || true
echo "post fingerprint: $($P -f "$REPO/docs/careers/migration-b-fingerprint.sql" | cut -d'|' -f1)"
echo "left behind: column=$($P -c "select count(*) from pg_attribute where attrelid='public.careers_jobs'::regclass and attname='application_method'") switch=$($P -c "select count(*) from pg_proc where proname='careers_native_applications_enabled'") rehearsal_jobs=$($P -c "select count(*) from public.careers_jobs where slug like 'rehearsal-%'") jobs=$($P -c "select count(*) from public.careers_jobs") staff=$($P -c "select count(*) from public.careers_admin_users")"
