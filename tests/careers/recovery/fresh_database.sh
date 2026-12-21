#!/usr/bin/env bash
# RECOVERY DRILL, local only. Builds a SECOND, empty database (its own PostgreSQL cluster in /tmp/careers-restore,
# port 5498) from the installed migrations plus the proposed D, E and F, exactly as a replacement project would be
# built before a recovery, and serves it through its own PostgREST on 127.0.0.1:3996. Nothing is copied from the
# source database: whatever the restored system holds afterwards came out of the encrypted backup.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$HERE/../../.."; D=/tmp/careers-restore; SECRET='local-test-secret-not-used-anywhere-else-0123456789'
pkill -f "postgrest $D" 2>/dev/null || true
CAREERS_DB_DIR=$D CAREERS_DB_PORT=5498 bash "$REPO/tests/careers/bootstrap_local_db.sh" "$REPO/docs/careers/proposed-applications-migration-d.sql" "$REPO/docs/careers/proposed-applications-migration-e.sql" "$REPO/docs/careers/proposed-applications-migration-f.sql" >/dev/null 2>&1
# Hosted Supabase lets the migration role suspend record rules for one transaction; the local stand-in is given the same.
psql -h $D -p 5498 -U supabase_admin -d postgres -q -v ON_ERROR_STOP=1 -c "GRANT SET ON PARAMETER session_replication_role TO postgres"
printf 'db-uri = "postgres://postgres@/postgres?host=%s&port=5498"\ndb-schemas = "public"\ndb-anon-role = "anon"\ndb-pool = 10\njwt-secret = "%s"\nserver-host = "127.0.0.1"\nserver-port = 3996\n' "$D" "$SECRET" > $D/postgrest.conf
nohup nix shell nixpkgs#postgrest -c postgrest $D/postgrest.conf > $D/postgrest.log 2>&1 &
for i in $(seq 1 60); do curl -sf http://127.0.0.1:3996/ >/dev/null 2>&1 && break; sleep 0.5; done
curl -sf http://127.0.0.1:3996/ >/dev/null && echo "fresh database ready"
