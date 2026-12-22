#!/usr/bin/env bash
# RECOVERY DRILL in an ISOLATED environment. PREPARED; reads the backup store, changes nothing in it, and never
# connects to the hosted database. It proves that the newest encrypted database export in the backup store can be
# turned into a working database: download, decrypt, consistency check, complete erasure ledger, mandatory scrub,
# load into an EMPTY PostgreSQL built here from the same migrations, integrity checks, access opened last.
# Where: Google Cloud Shell (or any Linux with PostgreSQL server programs, psql, python3 and bun or npx).
#   bash deploy/careers-applications/recovery-drill.sh          asks for the five backup values, hidden; nothing is stored
# Local validation only: DRILL_STORE_DIR=<directory standing in for the store> CAREERS_BACKUP_KEY=<key> bash ...
# The decrypted export exists only in a private memory-backed folder and in the temporary database; both are destroyed
# when the script ends, whatever happens. Output: counts and PASS/FAIL lines only, never a record or a value.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"; PORT=${DRILL_PORT:-5497}
T="$(mktemp -d -p /dev/shm careers-drill.XXXXXX 2>/dev/null || mktemp -d)"; chmod 700 "$T"; D="$(mktemp -d /tmp/careers-drill-db.XXXXXX)"; N=0; BAD=0
cleanup() {
  I=$(command -v pg_ctl || ls /usr/lib/postgresql/*/bin/pg_ctl 2>/dev/null | sort -V | tail -1 || true)
  if [ -n "$I" ] && [ -d "$D/data" ]; then if [ "$(id -u)" = 0 ]; then runuser -u nobody -- "$I" -D "$D/data" -m immediate stop >/dev/null 2>&1; else "$I" -D "$D/data" -m immediate stop >/dev/null 2>&1; fi; fi
  rm -rf "$T" "$D"; unset CAREERS_BACKUP_KEY CAREERS_R2_ENDPOINT CAREERS_R2_BUCKET CAREERS_R2_ACCESS_KEY_ID CAREERS_R2_SECRET_ACCESS_KEY
  echo "Temporary database and decrypted files destroyed."
}
trap cleanup EXIT
ok() { N=$((N+1)); if [ "$2" = 0 ]; then echo "PASS  R$(printf %02d $N) $1"; else echo "FAIL  R$(printf %02d $N) $1${3:+ ($3)}"; BAD=$((BAD+1)); fi; }
stop() { echo "DRILL STOPPED: $1"; exit 1; }
if command -v bun >/dev/null; then BUN=(bun); elif command -v npx >/dev/null; then BUN=(npx --yes bun@1); else stop "neither bun nor npx is installed"; fi
command -v psql >/dev/null && command -v python3 >/dev/null || stop "psql and python3 are required"
if ! command -v initdb >/dev/null && ! ls /usr/lib/postgresql/*/bin/initdb >/dev/null 2>&1; then
  echo "Installing the PostgreSQL server programs (used only for the temporary database) ..."; sudo apt-get install -y -qq postgresql >/dev/null 2>&1 || stop "PostgreSQL could not be installed"
fi
if [ -n "${DRILL_STORE_DIR:-}" ]; then export CAREERS_RECOVERY_DRILL_DIR="$DRILL_STORE_DIR"; echo "LOCAL VALIDATION: a directory stands in for the backup store."
else
  IFS= read -rsp 'Endpoint: ' CAREERS_R2_ENDPOINT; echo; IFS= read -rsp 'Bucket name: ' CAREERS_R2_BUCKET; echo; IFS= read -rsp 'Access Key ID: ' CAREERS_R2_ACCESS_KEY_ID; echo
  IFS= read -rsp 'Secret Access Key: ' CAREERS_R2_SECRET_ACCESS_KEY; echo; IFS= read -rsp 'Backup key (CAREERS_BACKUP_KEY): ' CAREERS_BACKUP_KEY; echo
  export CAREERS_R2_ENDPOINT CAREERS_R2_BUCKET CAREERS_R2_ACCESS_KEY_ID CAREERS_R2_SECRET_ACCESS_KEY CAREERS_BACKUP_KEY
fi
tool() { "${BUN[@]}" "$REPO/scripts/careers/backup-tool.ts" "$@"; }
last() { printf '%s' "${1##*$'\n'}"; }   # the last line of a tool's output
P=(psql -h "$D" -p "$PORT" -U postgres -d postgres -Atq -v ON_ERROR_STOP=1)

# ---- 1. the export, out of the backup store
NAME="$(tool list db/ 2>"$T/err" | tail -1)"; [ -n "$NAME" ] || stop "no database export in the backup store ($(tail -1 "$T/err"))"
echo "Newest export in the store: $NAME"
tool fetch "$NAME" "$T/sealed" >/dev/null 2>"$T/err"; ok "the encrypted export was downloaded" $? "$(tail -1 "$T/err")"
grep -aq 'careers_applications' "$T/sealed"; ok "the stored export is not readable without the key" $(( $? == 0 ? 1 : 0 ))
OUT="$(tool open "$T/sealed" "$NAME" "$T/export.json" 2>&1)"; RC=$?; OUT="$(last "$OUT")"; ok "the export opens with the backup key: ${OUT#export of }" $RC
[ -s "$T/export.json" ] || stop "the export could not be opened; nothing was loaded"
OUT="$(tool check "$T/export.json" 2>&1)"; RC=$?; ok "the export is internally consistent" $RC "$(last "$OUT")"
tool ledger "$T/export.json" "$T/no-ledger.json" >/dev/null 2>&1; [ ! -e "$T/no-ledger.json" ]; ok "without a statement about emergency erasure notices no ledger is written" $?
# The statement itself. In a REAL recovery it is the operator's, after searching the team mailbox for "Careers: erasure
# without backup record". The drill uses DRILL_NOTICES (a file with those messages) or, without it, NONE-RECEIVED.
NOTICES="${DRILL_NOTICES:-NONE-RECEIVED}"; echo "Emergency erasure notices for this drill: $([ "$NOTICES" = NONE-RECEIVED ] && echo 'none (drill default; a real recovery requires the mailbox search)' || echo "file $NOTICES")"
OUT="$(tool ledger "$T/export.json" "$T/ledger.json" "$NOTICES" 2>&1)"; RC=$?; OUT="$(last "$OUT")"; ok "the erasure ledger is complete: ${OUT#complete: }" $RC
[ -s "$T/ledger.json" ] || stop "the erasure ledger is not proven complete, so nothing is loaded. Run "gcp-operator.sh records" (after the remediation is deployed), then repeat the drill. Detail: $OUT"
tool sql "$T/export.json" "$T/no.sql" "$T/no2.sql" >/dev/null 2>&1; [ ! -e "$T/no.sql" ]; ok "an export that was not scrubbed cannot become a load script" $?
OUT="$(tool scrub "$T/export.json" "$T/ledger.json" "$T/clean.json" 2>&1)"; RC=$?; OUT="$(last "$OUT")"; ok "every erasure applied to the export: ${OUT#erasures applied: }" $RC
OUT="$(tool sql "$T/clean.json" "$T/load.sql" "$T/enable.sql" 2>&1)"; RC=$?; OUT="$(last "$OUT")"; OUT="${OUT%%;*}"; ok "load script written: ${OUT#load script: }" $RC
[ -s "$T/load.sql" ] || stop "no load script"

# ---- 2. an empty database, built here from the same migrations (its own PostgreSQL, local socket only)
CAREERS_DB_DIR="$D" CAREERS_DB_PORT="$PORT" bash "$REPO/tests/careers/bootstrap_local_db.sh" "$REPO/docs/careers/proposed-applications-migration-d.sql" "$REPO/docs/careers/proposed-applications-migration-e.sql" "$REPO/docs/careers/proposed-applications-migration-f.sql" >"$T/boot.log" 2>&1
ok "an empty database was built from the migrations (isolated, no network address)" $? "$(tail -2 "$T/boot.log" | tr '\n' ' ')"
psql -h "$D" -p "$PORT" -U supabase_admin -d postgres -q -v ON_ERROR_STOP=1 -c "GRANT SET ON PARAMETER session_replication_role TO postgres" || stop "the temporary database is not usable"
[ "$("${P[@]}" -c "select count(*) from public.careers_applications")" = 0 ] || stop "the temporary database is not empty"

# ---- 3. load: refused without the staff sign-in identities, then loaded once, never twice
python3 - "$T/clean.json" > "$T/facts" <<'PY'
import json, sys
e = json.load(open(sys.argv[1])); t = e["tables"]; staff = t.get("careers_admin_users", [])
print('STAFF_IDS="%s"' % ",".join("('%s')" % r["user_id"] for r in staff)); print("ACTIVE=%d" % sum(1 for r in staff if r.get("active") is True))
print("PUBLIC=%d" % len(t.get("careers_public_positions", []))); print("ERASED=%d" % sum(1 for r in t.get("careers_applications", []) if r.get("anonymized_at")))
print("COUNTS=" + ",".join("%s:%d" % (k, len(v)) for k, v in sorted(t.items()) if k != "careers_public_positions"))
PY
. "$T/facts"
if [ -n "$STAFF_IDS" ]; then "${P[@]}" -f "$T/load.sql" >/dev/null 2>"$T/err"; RC=$?; grep -q 'RECOVERY_STOPPED' "$T/err" && [ $RC != 0 ] && [ "$("${P[@]}" -c "select count(*) from public.careers_jobs")" = 0 ]; ok "without the staff sign-in identities nothing is loaded" $?
  "${P[@]}" -c "insert into auth.users(id) values $STAFF_IDS on conflict do nothing" >/dev/null || stop "stand-in identities"; fi   # stand-in for recreating the identities with their ids
OUT="$("${P[@]}" -f "$T/load.sql" 2>"$T/err")"; RC=$?; echo "$OUT" | grep -q '^loaded'; ok "the export was loaded in one transaction, with its own checks" $(( RC + $? )) "$(grep -o 'RECOVERY_STOPPED.*' "$T/err" | head -1 | cut -c1-200)"
"${P[@]}" -f "$T/load.sql" >/dev/null 2>&1; ok "a second load is refused" $(( $? == 0 ? 1 : 0 ))

# ---- 4. integrity before access
GOT="$(for kv in ${COUNTS//,/ }; do t=${kv%%:*}; printf '%s:%s,' "$t" "$("${P[@]}" -c "select count(*) from public.$t")"; done)"; [ "${GOT%,}" = "$COUNTS" ]; ok "every table holds exactly the rows of the export ($(echo "$COUNTS" | sed 's/careers_//g; s/,/ /g'))" $?
[ "$("${P[@]}" -c "select concat_ws('|', (select count(*) from public.careers_admin_users where active), (select count(*) from public.careers_public_positions), public.careers_native_applications_enabled())")" = "0|0|f" ]; ok "nobody has access, nothing is public, applications are off" $?
[ "$("${P[@]}" -c "select concat_ws('|', count(*), count(*) filter (where submitted_first_name is not null or submitted_last_name is not null or submitted_email is not null or submitted_phone is not null or comments is not null), (select count(*) from public.careers_application_documents d join public.careers_applications x on x.id=d.application_id where x.anonymized_at is not null and (d.deleted_at is null or d.original_filename <> '[redacted]'))) from public.careers_applications where anonymized_at is not null")" = "$ERASED|0|0" ]
ok "$ERASED erased applications are anonymized: no personal field, no live document, no file name" $?
[ "$("${P[@]}" -c "select count(*) from public.careers_erasure_log e where e.scope in ('anonymized','full') and e.application_id is not null and not exists (select 1 from public.careers_applications a where a.id=e.application_id and a.anonymized_at is not null)")" = 0 ]; ok "every erasure in the ledger is in force in the restored records" $?
"${P[@]}" -c "set role service_role; update public.careers_applications set anonymized_at = null where anonymized_at is not null" >/dev/null 2>&1; A=$?; "${P[@]}" -c "set role service_role; delete from public.careers_erasure_log" >/dev/null 2>&1; B=$?
[ "$ERASED" = 0 ] || [ $A != 0 ]; A=$?; [ "$("${P[@]}" -c "select count(*) from public.careers_erasure_log")" != 0 ] || [ $B = 0 ]; ok "the record rules are in force again: an erasure cannot be undone and the ledger cannot be emptied" $(( A + $? ))

# ---- 5. access, last
OUT="$("${P[@]}" -f "$T/enable.sql" 2>"$T/err")"; RC=$?; echo "$OUT" | grep -q '^access enabled'; ok "access opened last" $(( RC + $? )) "$(grep -o 'RECOVERY_STOPPED.*' "$T/err" | head -1 | cut -c1-200)"
[ "$("${P[@]}" -c "select concat_ws('|', (select count(*) from public.careers_admin_users where active), (select count(*) from public.careers_public_positions), (select count(*) from public.careers_public_positions where left(slug,16)='acceptance-test-'))")" = "$ACTIVE|$PUBLIC|0" ]; ok "staff ($ACTIVE active) and the public vacancy list ($PUBLIC) are as exported; no fictional vacancy is public" $?
"${P[@]}" -f "$T/enable.sql" >/dev/null 2>&1; ok "opening access twice is refused" $(( $? == 0 ? 1 : 0 ))
echo; if [ $BAD = 0 ]; then echo "RECOVERY DRILL PASSED: $N of $N checks, export $NAME"; else echo "RECOVERY DRILL FAILED: $BAD of $N checks failed, export $NAME"; fi
[ $BAD = 0 ]
