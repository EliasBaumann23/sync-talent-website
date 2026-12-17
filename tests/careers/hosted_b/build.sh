#!/usr/bin/env bash
# Assembles the Migration B rehearsal: head + harness + fictional existing vacancies + Migration B (its BEGIN/COMMIT lines
# removed, nothing else) + B tests + Migration A/E/X tests (unchanged files, X4 replaced by B20) + B tests + result.
# Usage: build.sh ADMIN_ID EDITOR_ID OUTSIDER_ID LEAVER_ID PRE_FINGERPRINT > out.sql   (identities: temporary Auth accounts)
set -euo pipefail; cd "$(dirname "$0")"
[ $# -eq 5 ] || { echo "five arguments required" >&2; exit 1; }
M=../../../docs/careers/proposed-applications-migration-b.sql; H=../hosted
[ "$(grep -c $'\r' "$M" || true)" = 0 ] || { echo "carriage return in the migration" >&2; exit 1; }
OUT=$(mktemp)
{ python3 - "$@" <<'PY'
import sys
h=open('00_head.sql').read().replace('@@FINGERPRINT_LINES@@', open('fingerprint_lines.sql').read().rstrip('\n'))
for k,v in zip(['ADMIN','EDITOR','OUTSIDER','LEAVER','FPRE'], sys.argv[1:]): h=h.replace('@@'+k+'@@', v)
assert '@@' not in h; sys.stdout.write(h)
PY
  cat 10_harness.sql 11_legacy.sql; grep -vxE '(BEGIN|COMMIT);' "$M"; cat 30_tests_b1.sql 40_enable.sql
  cat $H/20_tests_a.sql $H/20_tests_b.sql $H/20_tests_c.sql; sed "/^SELECT pg_temp.test('X4'/,\$d" $H/20_tests_d.sql
  cat 50_tests_b2.sql 99_tail.sql; } > "$OUT"
[ "$(grep -cxE '\s*COMMIT;?\s*' "$OUT" || true)" = 0 ] || { echo "COMMIT found" >&2; exit 1; }
[ "$(tail -1 "$OUT")" = "ROLLBACK;" ] || { echo "does not end in ROLLBACK" >&2; exit 1; }
cat "$OUT"; rm -f "$OUT"
