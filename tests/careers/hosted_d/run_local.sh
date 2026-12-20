#!/usr/bin/env bash
# Runs the Migration D rehearsal against the ISOLATED local database only (never the connected project).
# Usage: run_local.sh [lf|crlf]
set -euo pipefail; HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$HERE/../../.."; MODE="${1:-lf}"
bash "$REPO/tests/careers/bootstrap_local_db.sh" >/dev/null 2>&1
P="psql -h /tmp/careers-sql -p 5499 -U postgres -Atq"
# one pre-existing fictional external draft, like the single vacancy on hosted
$P -c "set role service_role; insert into public.careers_jobs(slug,title,application_method) values('existing-draft','Existing Draft','external')"
FPRE=$($P -f "$REPO/docs/careers/migration-b-fingerprint.sql" | cut -d'|' -f1)
VAC=$($P -c "SELECT md5(coalesce(string_agg(to_jsonb(j)::text, '|' ORDER BY j.id), '')) FROM (SELECT id, reference, slug, title, status, application_url, published_at, expires_at, created_at, updated_at, updated_by FROM public.careers_jobs) j")
"$HERE/build.sh" "$FPRE" "$VAC" > /tmp/rehearsal_d.sql
[ "$MODE" = crlf ] && sed -i 's/$/\r/' /tmp/rehearsal_d.sql
echo "pre fingerprint: $FPRE"
$P -f /tmp/rehearsal_d.sql 2>&1 | grep -E "REHEARSAL|ERROR" | sed 's/ ## /\n## /g' || true
echo "post fingerprint: $($P -f "$REPO/docs/careers/migration-b-fingerprint.sql" | cut -d'|' -f1)"
echo "left behind: migration_d=$($P -c "select position('Migration D' in prosrc) > 0 from pg_proc where proname='careers_guard_document'") rehearsal_jobs=$($P -c "select count(*) from public.careers_jobs where slug like 'rehearsal-%'") jobs=$($P -c "select count(*) from public.careers_jobs") apps=$($P -c "select count(*) from public.careers_applications") documents=$($P -c "select count(*) from public.careers_application_documents") events=$($P -c "select count(*) from public.careers_application_events")"
