#!/usr/bin/env bash
# Interruption and failure at every critical phase of the acceptance run, against the LOCAL simulation only.
# Each scenario starts a fresh local stack, cuts the run at one point (kill = the process ends at once, as a crash or a
# closed terminal; fail = an error inside the run), executes acceptance-emergency-stop.sql twice, verifies containment
# (acceptance.ts contained), then completes the documented clean-up (recover, cleanup, teardown, finish).
#   prepare:P01:kill              identities created, nothing else
#   run:V01:kill                  switch on, fictional vacancy active, no application yet
#   run:V01:kill:blocked          the same, and a step of the stop cannot finish at first
#   run:A01:kill                  one application submitted, CV in quarantine, not inspected
#   run:A02:fail                  error inside the run: the script contains by itself, the stop completes it
#   run:A03:kill:teardownfirst    teardown executed too early: part 2 refuses, part 1 has contained
#   run:S01:kill:nostate          a CV released to the staff bucket; the state file (passwords, baseline) is lost
#   run:E01:kill                  one application erased, the others not
set -uo pipefail; HERE="$(cd "$(dirname "$0")" && pwd)"; RC=0; LOG=${INTERRUPTION_LOG:-/tmp/atlas-interruptions.log}; : > "$LOG"
for SC in ${SCENARIOS:-prepare:P01:kill run:V01:kill run:V01:kill:blocked run:A01:kill run:A02:fail run:A03:kill:teardownfirst run:S01:kill:nostate run:E01:kill}; do
  echo "===== $SC" | tee -a "$LOG"; ACCEPTANCE_DIR=/tmp/atlas-acceptance-interrupt bash "$HERE/run_local.sh" "$SC" >> "$LOG" 2>&1 || RC=1
  grep -E "^(WRONG|SCENARIO|FAIL )" "$LOG" | tail -n 12 | awk -v s="$SC" '/^SCENARIO/ && index($0, s) {print} /^WRONG|^FAIL / {print}' | sort -u
done
echo; echo "scenarios: $(grep -c '^SCENARIO .*PASSED' "$LOG") passed, $(grep -c '^SCENARIO .*FAILED' "$LOG") failed; checks OK $(grep -c '^OK ' "$LOG"), WRONG $(grep -c '^WRONG' "$LOG"). Log: $LOG"
exit $RC
