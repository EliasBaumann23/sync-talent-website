#!/usr/bin/env bash
# Assembles the Migration F rehearsal: head + harness (Migration B's helpers, unchanged) + setup + Migration F (its
# BEGIN/COMMIT lines removed, nothing else) + helpers + the E tests + result. No sign-in identity is needed.
# Usage: build.sh PRE_FINGERPRINT VACANCY_CHECKSUM > out.sql
set -euo pipefail; cd "$(dirname "$0")"
[ $# -eq 2 ] || { echo "two arguments required" >&2; exit 1; }
M=../../../docs/careers/proposed-applications-migration-f.sql; B=../hosted_b; C=../hosted_c
[ "$(grep -c $'\r' "$M" || true)" = 0 ] || { echo "carriage return in the migration" >&2; exit 1; }
OUT=$(mktemp)
{ python3 - "$@" <<'PY'
import sys
h=open('00_head.sql').read().replace('@@FINGERPRINT_LINES@@', open('../hosted_c/fingerprint_lines.sql').read().rstrip('\n'))
for k,v in zip(['FPRE','VACANCY'], sys.argv[1:]): h=h.replace('@@'+k+'@@', v)
assert '@@' not in h; sys.stdout.write(h)
PY
  cat $B/10_harness.sql 11_setup.sql; grep -vxE '(BEGIN|COMMIT);' "$M"; cat 20_helpers.sql 30_tests_f.sql $B/99_tail.sql; } > "$OUT"
[ "$(grep -cxE '\s*COMMIT;?\s*' "$OUT" || true)" = 0 ] || { echo "COMMIT found" >&2; exit 1; }
[ "$(grep -ciE 'disable +(trigger|row level)|session_replication_role' "$OUT" || true)" = 0 ] || { echo "trigger or row security switch found" >&2; exit 1; }
[ "$(tail -1 "$OUT")" = "ROLLBACK;" ] || { echo "does not end in ROLLBACK" >&2; exit 1; }
cat "$OUT"; rm -f "$OUT"
