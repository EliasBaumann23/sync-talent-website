#!/usr/bin/env bash
# Assembles the Migration C rehearsal: head + harness (Migration B's, with substitution 1 of adapt.py) + setup + Migration C (its BEGIN/COMMIT
# lines removed, nothing else) + C tests with the switch off + simulated switch-on (Migration B's file, unchanged)
# + C tests + the earlier Migration A tests 01-34, 40, 41, E01-E12, X1-X3 with the adaptations listed in adapt.py + result.
# Usage: build.sh ADMIN_ID EDITOR_ID OUTSIDER_ID LEAVER_ID PRE_FINGERPRINT VACANCY_CHECKSUM > out.sql
set -euo pipefail; cd "$(dirname "$0")"
[ $# -eq 6 ] || { echo "six arguments required" >&2; exit 1; }
M=../../../docs/careers/proposed-applications-migration-c.sql; H=../hosted; B=../hosted_b
[ "$(grep -c $'\r' "$M" || true)" = 0 ] || { echo "carriage return in the migration" >&2; exit 1; }
OUT=$(mktemp)
{ python3 - "$@" <<'PY'
import sys
h=open('00_head.sql').read().replace('@@FINGERPRINT_LINES@@', open('fingerprint_lines.sql').read().rstrip('\n'))
for k,v in zip(['ADMIN','EDITOR','OUTSIDER','LEAVER','FPRE','VACANCY'], sys.argv[1:]): h=h.replace('@@'+k+'@@', v)
assert '@@' not in h; sys.stdout.write(h)
PY
  python3 adapt.py $B/10_harness.sql; cat 11_setup.sql; grep -vxE '(BEGIN|COMMIT);' "$M"; cat 20_tests_c0.sql $B/40_enable.sql 30_tests_c1.sql 35_tests_c2.sql
  python3 adapt.py $H/20_tests_a.sql $H/20_tests_b.sql $H/20_tests_c.sql $H/20_tests_d.sql
  cat 40_tail_checks.sql $B/99_tail.sql; } > "$OUT"
[ "$(grep -cxE '\s*COMMIT;?\s*' "$OUT" || true)" = 0 ] || { echo "COMMIT found" >&2; exit 1; }
[ "$(grep -ciE 'disable +(trigger|row level)|session_replication_role' "$OUT" || true)" = 0 ] || { echo "trigger or row security switch found" >&2; exit 1; }
[ "$(tail -1 "$OUT")" = "ROLLBACK;" ] || { echo "does not end in ROLLBACK" >&2; exit 1; }
cat "$OUT"; rm -f "$OUT"
