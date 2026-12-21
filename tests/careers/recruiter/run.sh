#!/usr/bin/env bash
# Runs the recruiter workspace's real data-access code against the isolated local database through a local PostgREST,
# with FICTIONAL data and locally signed sessions. Never contacts the hosted project.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; D=/tmp/careers-sql; SECRET='local-test-secret-not-used-anywhere-else-0123456789'
bash "$HERE/../bootstrap_local_db.sh" "$HERE/../../../docs/careers/proposed-applications-migration-d.sql" "$HERE/../../../docs/careers/proposed-applications-migration-e.sql" "$HERE/../../../docs/careers/proposed-applications-migration-f.sql" >/dev/null 2>&1
psql -h $D -p 5499 -U postgres -q -f "$HERE/seed.sql" >/dev/null
pkill -f 'postgrest /tmp/careers-sql' 2>/dev/null || true
cat > $D/postgrest.conf <<C
db-uri = "postgres://postgres@/postgres?host=$D&port=5499"
db-schemas = "public"
db-anon-role = "anon"
jwt-secret = "$SECRET"
server-host = "127.0.0.1"
server-port = 3999
C
nix shell nixpkgs#postgrest -c postgrest $D/postgrest.conf > $D/postgrest.log 2>&1 &
PG=$!; trap 'kill $PG 2>/dev/null || true' EXIT
for i in $(seq 1 60); do curl -sf http://127.0.0.1:3999/ >/dev/null 2>&1 && break; sleep 0.5; done
cd "$HERE/../../.." && JWT_SECRET="$SECRET" bun run "$HERE/integration.ts"
