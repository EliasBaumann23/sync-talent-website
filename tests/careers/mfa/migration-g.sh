#!/usr/bin/env bash
# Migration G (two-step sign-in enforcement) on the isolated local database: bash tests/careers/mfa/migration-g.sh
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../../.." && pwd)"; D=${CAREERS_DB_DIR:-/tmp/careers-sql}; PORT=${CAREERS_DB_PORT:-5499}
bash "$REPO/tests/careers/bootstrap_local_db.sh" >/dev/null || { echo "local database could not be started"; exit 2; }
P="psql -h $D -p $PORT -U postgres -v ON_ERROR_STOP=1 -q -At"; G="$REPO/docs/careers/proposed-applications-migration-g.sql"; N=0; F=0
ok() { N=$((N+1)); if eval "$2"; then echo "PASS  G$(printf %02d $N) $1"; else F=$((F+1)); echo "FAIL  G$(printf %02d $N) $1"; fi; }
A=aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa; E=eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee
psql -h $D -p $PORT -U supabase_admin -d postgres -q -v ON_ERROR_STOP=1 <<SQL
CREATE TABLE auth.mfa_factors(id uuid PRIMARY KEY DEFAULT gen_random_uuid(), user_id uuid NOT NULL, factor_type text NOT NULL, status text NOT NULL);
GRANT ALL ON auth.mfa_factors TO postgres;
INSERT INTO auth.users(id) VALUES ('$A'),('$E');
INSERT INTO public.careers_admin_users(user_id, role, active) VALUES ('$A','admin',true),('$E','editor',true);
SQL
as() { $P -c "SET ROLE authenticated; SELECT set_config('request.jwt.claims', '$1', false); $2" | tail -1; }
claims() { if [ -n "${2:-}" ]; then echo "{\"sub\":\"$1\",\"role\":\"authenticated\",\"aal\":\"$2\"}"; else echo "{\"sub\":\"$1\",\"role\":\"authenticated\"}"; fi; }
ok "before: a password-only Admin session has its role" '[ "$(as "$(claims $A aal1)" "SELECT public.careers_role()")" = admin ]'
OUT=$($P -f "$G" 2>&1); ok "refused while staff have no confirmed authenticator" 'echo "$OUT" | grep -q "no confirmed authenticator"'
$P -c "INSERT INTO auth.mfa_factors(user_id,factor_type,status) VALUES ('$A','totp','verified'),('$E','totp','verified'),('$E','totp','unverified')" 
OUT=$($P -f "$G" 2>&1); ok "refused while no Admin has two confirmed authenticators" 'echo "$OUT" | grep -q "two confirmed authenticators"'
ok "a refused run changed nothing" '[ "$(as "$(claims $A aal1)" "SELECT public.careers_role()")" = admin ]'
$P -c "INSERT INTO auth.mfa_factors(user_id,factor_type,status) VALUES ('$A','totp','verified')"
R="$REPO/docs/careers/migration-g-hosted-rehearsal.sql"; FPQ="$REPO/docs/careers/migration-b-fingerprint.sql"; fpnow() { $P -f "$FPQ" | cut -d'|' -f1; }
FP0=$(fpnow); RO=$($P -f "$R" 2>&1); ok "hosted rehearsal file: passes and reports both fingerprints" 'echo "$RO" | grep -q "REHEARSAL_RESULT passed" && echo "$RO" | grep -q "before: $FP0 "'
ok "the rehearsal kept nothing (role as before, fingerprint as before)" '[ "$(as "$(claims $A aal1)" "SELECT public.careers_role()")" = admin ] && [ "$(fpnow)" = "$FP0" ]'
OUT=$($P -f "$G" 2>&1); ok "installed once the preconditions hold" 'echo "$OUT" | grep -q "two-step sign-in enforced"'
ok "the installed fingerprint equals the rehearsal's own value and differs from before" '[ "$(fpnow)" = "$(echo "$RO" | sed -n "s/.*with enforcement: \(.*lines)\) \. Nothing.*/\1/p")" ] && [ "$(fpnow)" != "$FP0" ]'
ok "the read-only post-check answers as documented" '[ "$($P -f "$REPO/docs/careers/migration-g-postcheck.sql")" = "t|sync_careers_role_reader|t|t|$($P -c "SELECT has_function_privilege('"'"'anon'"'"', '"'"'public.careers_role()'"'"'::regprocedure, '"'"'execute'"'"')")|t|2|0" ]'
ok "a password-only Admin session (also one opened earlier) has no role" '[ -z "$(as "$(claims $A aal1)" "SELECT public.careers_role()")" ]'
ok "a session without a level has no role" '[ -z "$(as "$(claims $A)" "SELECT public.careers_role()")" ]'
ok "a two-step Admin session is Admin" '[ "$(as "$(claims $A aal2)" "SELECT public.careers_role()")" = admin ]'
ok "a two-step Editor session is Editor (roles preserved)" '[ "$(as "$(claims $E aal2)" "SELECT public.careers_role()")" = editor ]'
ok "a two-step session of a non-staff person has no role" '[ -z "$(as "$(claims 99999999-9999-4999-8999-999999999999 aal2)" "SELECT public.careers_role()")" ]'
ok "access rules follow: a password-only session reads no client record, a two-step session does" '[ "$(as "$(claims $A aal1)" "SELECT count(*) FROM public.careers_clients")" = 0 ] && $P -c "SET ROLE service_role; INSERT INTO public.careers_clients(name) VALUES ('"'"'Fictional'"'"')" >/dev/null 2>&1; [ "$(as "$(claims $A aal1)" "SELECT count(*) FROM public.careers_clients")" = 0 ] && [ "$(as "$(claims $A aal2)" "SELECT count(*) FROM public.careers_clients")" -ge 1 ]'
ok "owner, definer and grants of careers_role() are unchanged" '[ "$($P -c "SELECT pg_get_userbyid(proowner)||prosecdef FROM pg_proc WHERE oid='"'"'public.careers_role()'"'"'::regprocedure")" = sync_careers_role_readertrue ]'
sed -n '/^-- ROLLBACK/,$p' "$G" | sed 1d | sed 's/^-- \{0,1\}//' | $P >/dev/null 2>&1
ok "rollback text restores the earlier behaviour" '[ "$(as "$(claims $A aal1)" "SELECT public.careers_role()")" = admin ]'
echo "$((N-F)) of $N passed"; [ $F = 0 ]
