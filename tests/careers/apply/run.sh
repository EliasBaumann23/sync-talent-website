#!/usr/bin/env bash
# Runs the staged application backend (supabase/staged-functions/_shared) against the isolated local database with
# Migration C applied, through a local PostgREST. File store, bot check and scanner are controlled stand-ins.
# FICTIONAL data only. Never contacts the hosted project. Set TURNSTILE_LIVE=1 to also call Cloudflare's public test keys.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$HERE/../../.."; D=/tmp/careers-sql; SECRET='local-test-secret-not-used-anywhere-else-0123456789'
# Migration C is installed (in supabase/migrations) since 18 Dec 2026. Migration D is a proposal: it is applied from
# docs/careers until it is installed too.
# Migrations D and E are applied from their proposal files until they are part of the installed migrations.
EXTRA=(); grep -lq 'Migration D' "$REPO"/supabase/migrations/*.sql || EXTRA+=("$REPO/docs/careers/proposed-applications-migration-d.sql")
grep -lq 'careers_guard_acceptance_job' "$REPO"/supabase/migrations/*.sql || EXTRA+=("$REPO/docs/careers/proposed-applications-migration-e.sql")
grep -lq 'careers_export_snapshot' "$REPO"/supabase/migrations/*.sql || EXTRA+=("$REPO/docs/careers/proposed-applications-migration-f.sql")
bash "$HERE/../bootstrap_local_db.sh" "${EXTRA[@]}" >/dev/null 2>&1
psql -h $D -p 5499 -U postgres -q -f "$HERE/seed.sql" >/dev/null
pkill -f 'postgrest /tmp/careers-sql' 2>/dev/null || true
cat > $D/postgrest.conf <<C
db-uri = "postgres://postgres@/postgres?host=$D&port=5499"
db-schemas = "public"
db-anon-role = "anon"
db-pool = 30
jwt-secret = "$SECRET"
server-host = "127.0.0.1"
server-port = 3999
C
nix shell nixpkgs#postgrest -c postgrest $D/postgrest.conf > $D/postgrest.log 2>&1 &
PG=$!; trap 'kill $PG 2>/dev/null || true' EXIT
for i in $(seq 1 60); do curl -sf http://127.0.0.1:3999/ >/dev/null 2>&1 && break; sleep 0.5; done
cd "$REPO"; RC=0
if [ "${ONLY:-}" != "package5" ]; then JWT_SECRET="$SECRET" bun run "$HERE/integration.ts" || RC=1; fi
echo; echo "== Package 5"; JWT_SECRET="$SECRET" bun run "$HERE/package5.ts" || RC=1
exit $RC
