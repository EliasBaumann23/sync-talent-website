#!/usr/bin/env bash
# Runs the COMPLETE Package 6 acceptance sequence against the local simulation (never the hosted project):
# local database with all migrations + D + E, PostgREST, the staged functions, the real scanner worker, a real browser
# on the local dev server. Order is exactly the hosted order: prepare -> setup.sql -> run -> teardown.sql -> finish.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$HERE/../../.."; D=/tmp/careers-sql; ACC="$REPO/deploy/careers-applications/acceptance"
SECRET='local-test-secret-not-used-anywhere-else-0123456789'; W=${SCANNER_TEST_DIR:-/tmp/scanwork}; WORK=${ACCEPTANCE_DIR:-/tmp/atlas-acceptance-local}
read -r CLAMD FRESH < /tmp/clam-paths || { echo "ClamAV is not installed for the tests (services/careers-scanner/tests/run_local.sh)"; exit 2; }
rm -rf "$WORK"; mkdir -p "$WORK"; bash "$ACC/make_fixtures.sh" "$WORK/fixtures" >/dev/null || exit 2
bash "$REPO/tests/careers/bootstrap_local_db.sh" "$REPO/docs/careers/proposed-applications-migration-d.sql" "$REPO/docs/careers/proposed-applications-migration-e.sql" "$REPO/docs/careers/proposed-applications-migration-f.sql" >/dev/null 2>&1 || exit 2
P="psql -h $D -p 5499 -U postgres -Atq -v ON_ERROR_STOP=1"
# like hosted: one real external draft vacancy and one real staff member exist before the run
$P -c "insert into auth.users(id) values ('99999999-9999-4999-8999-999999999999'); insert into public.careers_admin_users(user_id, role, active) values ('99999999-9999-4999-8999-999999999999','admin',true); set role service_role; insert into public.careers_jobs(slug,title,application_method) values('existing-draft','Existing Draft','external')" || exit 2
psql -h $D -p 5499 -U supabase_admin -d postgres -Atq -v ON_ERROR_STOP=1 -c "alter table auth.users add column if not exists email text" || exit 2
pkill -f 'postgrest /tmp/careers-sql' 2>/dev/null; pkill -f 'acceptance/local-stack.ts' 2>/dev/null
printf 'db-uri = "postgres://postgres@/postgres?host=%s&port=5499"\ndb-schemas = "public"\ndb-anon-role = "anon"\ndb-pool = 30\njwt-secret = "%s"\nserver-host = "127.0.0.1"\nserver-port = 3999\n' "$D" "$SECRET" > $D/postgrest.conf
nix shell nixpkgs#postgrest -c postgrest $D/postgrest.conf > $D/postgrest.log 2>&1 & PG=$!
for i in $(seq 1 60); do curl -sf http://127.0.0.1:3999/ >/dev/null 2>&1 && break; sleep 0.5; done
HOSTED="https://whshftshatlasonqjsxe.supabase.co"
openssl req -x509 -newkey rsa:2048 -nodes -keyout "$WORK/tls.key" -out "$WORK/tls.crt" -days 2 -subj "/CN=whshftshatlasonqjsxe.supabase.co" >/dev/null 2>&1 || exit 2
( cd "$REPO" && JWT_SECRET="$SECRET" STACK_PUBLIC_BASE="$HOSTED" STACK_TLS_CERT="$WORK/tls.crt" STACK_TLS_KEY="$WORK/tls.key" SCANNER_DIR="$REPO/services/careers-scanner" SCANNER_SIGNATURES="$W/db" SCANNER_CLAMD="$CLAMD" SCANNER_FRESHCLAM="$FRESH" bun tests/careers/acceptance/local-stack.ts > "$WORK/stack.log" 2>&1 ) & ST=$!
trap 'kill $PG $ST 2>/dev/null; pkill -f "acceptance/local-stack.ts" 2>/dev/null; pkill -f "app.server" 2>/dev/null' EXIT
for i in $(seq 1 60); do curl -sf http://127.0.0.1:3998/__local/keys >/dev/null 2>&1 && break; sleep 0.5; done
KEYS="$(curl -sf http://127.0.0.1:3998/__local/keys)" || { echo "the local stack did not start"; cat "$WORK/stack.log"; exit 2; }
export ACCEPTANCE_TARGET=local ACCEPTANCE_DIR="$WORK" ACCEPTANCE_SITE="${ACCEPTANCE_SITE:-http://localhost:8080}" SUPABASE_URL=http://127.0.0.1:3998
export SUPABASE_SERVICE_ROLE_KEY="$(python3 -c 'import json,sys; print(json.load(sys.stdin)["service"])' <<<"$KEYS")" SUPABASE_PUBLISHABLE_KEY="$(python3 -c 'import json,sys; print(json.load(sys.stdin)["anon"])' <<<"$KEYS")"
export ACC_HOST_MAP="whshftshatlasonqjsxe.supabase.co=127.0.0.1:3997" ACC_STUB_VERIFICATION=1
# The local sign-in stand-in keeps e-mail addresses in memory; the setup script reads them from auth.users like on hosted.
sync_emails() { curl -sf -H "Authorization: Bearer $SUPABASE_SERVICE_ROLE_KEY" http://127.0.0.1:3998/auth/v1/admin/users | python3 -c 'import json,sys
for u in json.load(sys.stdin)["users"]: print("update auth.users set email=%s where id=%s;" % (repr(u["email"]), repr(u["id"])))' | $P >/dev/null; }
cd "$ACC"; RC=0
bun acceptance.ts prepare || RC=1
sync_emails; echo "--- acceptance-setup.sql"; $P -f acceptance-setup.sql || RC=1
bun acceptance.ts run || RC=1
echo "--- acceptance-teardown.sql"; $P -f acceptance-teardown.sql || RC=1
bun acceptance.ts finish || RC=1
echo "--- local stand-ins: $(curl -sf http://127.0.0.1:3998/__local/state | python3 -c 'import json,sys; s=json.load(sys.stdin); print("stored files", len(s["objects"]), "| emails handed to the stand-in", len(s["sent"]), "| backup objects", len(s["backup"]), "| real worker", s["worker"])')"
exit $RC
