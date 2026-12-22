#!/usr/bin/env bash
# Isolated local PostgreSQL for proposal tests ONLY (socket /tmp/careers-sql, port 5499; the recovery drill uses a
# second, separate one through CAREERS_DB_DIR and CAREERS_DB_PORT).
# Never touches the connected Supabase project. Rebuilds from scratch each run.
# Hosted-like on purpose: migrations run as a NON-superuser "postgres" (as on hosted Supabase), and schema public carries
# the hosted default privileges that hand anon/authenticated/service_role full rights on every new table and function.
set -euo pipefail
# The server programs: on the PATH, or where Debian/Ubuntu packages put them (Cloud Shell). PostgreSQL refuses to run
# as root, so root hands the cluster to "nobody"; any other user runs it directly.
I=$(command -v initdb || ls /usr/lib/postgresql/*/bin/initdb 2>/dev/null | sort -V | tail -1 || true); [ -n "$I" ] || { echo "PostgreSQL server programs (initdb) not found" >&2; exit 2; }
B=$(dirname "$(readlink -f "$I")"); D=${CAREERS_DB_DIR:-/tmp/careers-sql}; PORT=${CAREERS_DB_PORT:-5499}; REPO="$(cd "$(dirname "$0")/../.." && pwd)"
AS=(); [ "$(id -u)" != 0 ] || AS=(runuser -u nobody --)
"${AS[@]}" $B/pg_ctl -D $D/data -m immediate stop >/dev/null 2>&1 || true
rm -rf $D; mkdir -p $D; [ "$(id -u)" != 0 ] || chown nobody $D
"${AS[@]}" $B/initdb -D $D/data -U supabase_admin -A trust >/dev/null
"${AS[@]}" $B/pg_ctl -D $D/data -o "-p $PORT -k $D -c listen_addresses=''" -l $D/log -w start >/dev/null
P="psql -h $D -p $PORT -U postgres -v ON_ERROR_STOP=1 -q"
psql -h $D -p $PORT -U supabase_admin -d postgres -v ON_ERROR_STOP=1 -q <<'SQL'
CREATE ROLE postgres LOGIN NOSUPERUSER CREATEROLE CREATEDB BYPASSRLS;
ALTER DATABASE postgres OWNER TO postgres;
CREATE ROLE anon NOLOGIN; CREATE ROLE authenticated NOLOGIN; CREATE ROLE service_role NOLOGIN BYPASSRLS;
GRANT USAGE ON SCHEMA public TO anon, authenticated, service_role;
CREATE SCHEMA auth; CREATE TABLE auth.users(id uuid PRIMARY KEY);
CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS $$
 select coalesce(nullif(current_setting('request.jwt.claim.sub', true), ''), (nullif(current_setting('request.jwt.claims', true), '')::jsonb ->> 'sub'))::uuid $$;
GRANT USAGE ON SCHEMA auth TO anon, authenticated, service_role, postgres;
GRANT ALL ON auth.users TO postgres;
GRANT anon, authenticated, service_role TO postgres WITH ADMIN OPTION;
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public GRANT ALL ON TABLES TO anon, authenticated, service_role;
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public GRANT ALL ON FUNCTIONS TO anon, authenticated, service_role;
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public GRANT ALL ON SEQUENCES TO anon, authenticated, service_role;
SQL
# Base = the stored migrations up to Migration C. Later stored files are hosted records of Migrations E and F (passed
# here as arguments, after D, by the tests that need them) and of acceptance-run steps, which need a run's own state.
BASE_UNTIL=${CAREERS_BASE_UNTIL:-20261218224431}
for f in "$REPO"/supabase/migrations/*.sql; do n=$(basename "$f"); [ "${n%%_*}" -le "$BASE_UNTIL" ] || continue; $P -f "$f" >/dev/null; done
for f in "$@"; do $P -f "$f"; done
echo "local database ready"
