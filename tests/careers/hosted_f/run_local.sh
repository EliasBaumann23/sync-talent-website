#!/usr/bin/env bash
# Runs the Migration F rehearsal against the ISOLATED local database only (never the connected project).
# Usage: run_local.sh [lf|crlf]
set -euo pipefail; HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$HERE/../../.."; MODE="${1:-lf}"
bash "$REPO/tests/careers/bootstrap_local_db.sh" "$REPO/docs/careers/proposed-applications-migration-d.sql" "$REPO/docs/careers/proposed-applications-migration-e.sql" >/dev/null 2>&1
P="psql -h /tmp/careers-sql -p 5499 -U postgres -Atq"
# one pre-existing fictional external draft, like the single vacancy on hosted
$P -c "set role service_role; insert into public.careers_jobs(slug,title,application_method) values('existing-draft','Existing Draft','external')"
FPRE=$($P -f "$REPO/docs/careers/migration-b-fingerprint.sql" | cut -d'|' -f1)
VAC=$($P -c "SELECT md5(coalesce(string_agg(to_jsonb(j)::text, '|' ORDER BY j.id), '')) FROM (SELECT id, reference, slug, title, status, application_url, published_at, expires_at, created_at, updated_at, updated_by FROM public.careers_jobs) j")
"$HERE/build.sh" "$FPRE" "$VAC" > /tmp/rehearsal_f.sql
[ "$MODE" = crlf ] && sed -i 's/$/\r/' /tmp/rehearsal_f.sql
echo "pre fingerprint: $FPRE"
$P -f /tmp/rehearsal_f.sql 2>&1 | grep -E "REHEARSAL|ERROR" | sed 's/ ## /\n## /g' || true
echo "post fingerprint: $($P -f "$REPO/docs/careers/migration-b-fingerprint.sql" | cut -d'|' -f1)"
echo "left behind: migration_f=$($P -c "select to_regprocedure('public.careers_export_snapshot()') is not null") test_jobs=$($P -c "select count(*) from public.careers_jobs where slug like 'rehearsal-%' or slug like 'acceptance-test-%'") jobs=$($P -c "select count(*) from public.careers_jobs") switch=$($P -c "select public.careers_native_applications_enabled()")"
