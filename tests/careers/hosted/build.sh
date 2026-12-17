#!/usr/bin/env bash
# Assembles the rehearsal script: wrapper + Migration A (its BEGIN/COMMIT lines removed, nothing else) + tests + result.
set -euo pipefail; cd "$(dirname "$0")"
M=../../../docs/careers/proposed-applications-migration-a.sql
{ cat 00_head.sql; grep -vxE '(BEGIN|COMMIT);' "$M"; cat 10_harness.sql 20_tests_*.sql 99_tail.sql; } > /tmp/rehearsal.sql
[ "$(grep -cxE '(BEGIN|COMMIT);' "$M")" = 2 ] && ! grep -qiE '^\s*COMMIT' /tmp/rehearsal.sql && [ "$(grep -cxE 'BEGIN;' /tmp/rehearsal.sql)" = 1 ] && [ "$(tail -1 /tmp/rehearsal.sql)" = "ROLLBACK;" ] && echo "built: $(wc -c < /tmp/rehearsal.sql) bytes, no COMMIT"
