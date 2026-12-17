#!/usr/bin/env bash
# Isolated local PostgreSQL for proposal tests ONLY (socket /tmp/careers-sql, port 5499).
# Never touches the connected Supabase project. Rebuilds from scratch each run.
set -euo pipefail
B=$(dirname "$(readlink -f "$(command -v initdb)")"); D=/tmp/careers-sql; REPO="$(cd "$(dirname "$0")/../.." && pwd)"
runuser -u nobody -- $B/pg_ctl -D $D/data -m immediate stop >/dev/null 2>&1 || true
rm -rf $D; mkdir -p $D; chown nobody $D
runuser -u nobody -- $B/initdb -D $D/data -U postgres -A trust >/dev/null
runuser -u nobody -- $B/pg_ctl -D $D/data -o "-p 5499 -k $D -c listen_addresses=''" -l $D/log -w start >/dev/null
P="psql -h $D -p 5499 -U postgres -v ON_ERROR_STOP=1 -q"
$P <<'SQL'
CREATE ROLE anon NOLOGIN; CREATE ROLE authenticated NOLOGIN; CREATE ROLE service_role NOLOGIN BYPASSRLS;
GRANT USAGE ON SCHEMA public TO anon, authenticated, service_role;
CREATE SCHEMA auth; CREATE TABLE auth.users(id uuid PRIMARY KEY);
CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS $$
 select coalesce(nullif(current_setting('request.jwt.claim.sub', true), ''), (nullif(current_setting('request.jwt.claims', true), '')::jsonb ->> 'sub'))::uuid $$;
GRANT USAGE ON SCHEMA auth TO anon, authenticated, service_role;
SQL
for f in "$REPO"/supabase/migrations/*.sql; do $P -f "$f" >/dev/null; done
for f in "$@"; do $P -f "$f"; done
echo "local database ready"
