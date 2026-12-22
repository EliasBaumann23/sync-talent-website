#!/usr/bin/env bash
# PACKAGE 6 REMEDIATION: the owner's operator commands, for Google Cloud Shell. PREPARED; each command is run by Elias.
# They call the existing operator endpoint careers-housekeeping with CAREERS_CRON_SECRET (asked for once, hidden) and
# never change the production Scheduler job. Nothing here deploys, migrates or opens the acceptance window.
#   bash gcp-operator.sh scheduler                  read-only: the production job must be PAUSED, no temporary job may exist
#   bash gcp-operator.sh records                    AFTER the remediation is deployed: writes every missing erasure record to the store, reports what is outstanding
#   bash gcp-operator.sh events                     read-only: what the email provider says became of the emails it accepted (delivered, bounced, ...)
#   bash gcp-operator.sh reconcile                  only if the remediation is NOT deployed: one backup run and two backup checks (same purpose as "records")
#   bash gcp-operator.sh start [ROUNDS, default 120]  targeted acceptance: scanner triggers and a backup loop, both in tmux
#   bash gcp-operator.sh restore <Z> <X> <Y>        targeted acceptance: three restore requests (document ids given by Lovable)
#   bash gcp-operator.sh stop                       stops both, removes the temporary secret file, shows the Scheduler state
#   bash gcp-operator.sh drill                      isolated database recovery drill (recovery-drill.sh)
# The secret is kept only in ONE memory-backed file, readable by you alone, named below; "stop" and the end of the
# backup loop remove exactly that file. Output and log hold the endpoint's answers only (counts and outcomes).
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; SCANNER="$HERE/../careers-scanner"
URL="${OPERATOR_URL:-https://whshftshatlasonqjsxe.supabase.co/functions/v1/careers-housekeeping}"
PROJECT=sync-talent-atlas-scanner; REGION=us-east4; JOB=careers-scanner-poll
F="/dev/shm/careers-cron-header.$(id -u)"; LOG="$HOME/careers-operator.log"
secret() { [ -s "$F" ] && return 0; IFS= read -rsp 'CAREERS_CRON_SECRET (hidden): ' K; echo; [ ${#K} -ge 32 ] || { echo "STOP: that is not the secret (shorter than 32 characters)"; unset K; exit 1; }; ( umask 077; printf 'header = "x-careers-cron: %s"\n' "$K" > "$F" ); unset K; }
forget() { rm -f -- "$F"; [ ! -e "$F" ] && echo "TEMPORARY SECRET FILE: removed ($F)" || echo "TEMPORARY SECRET FILE: STILL PRESENT ($F)"; }
task() { curl -s -m 200 -w ' HTTP %{http_code}\n' -K "$F" -H 'Content-Type: application/json' -d "$1" "$URL"; }
scheduler() {
  command -v gcloud >/dev/null || { echo "SCHEDULER: gcloud not available here"; return 1; }
  local jobs; jobs="$(gcloud scheduler jobs list --project "$PROJECT" --location "$REGION" --format='value(name.basename(),state)' 2>/dev/null)" || { echo "SCHEDULER: could not be read"; return 1; }
  echo "$jobs" | sed 's/^/  /'
  local prod; prod="$(echo "$jobs" | awk -v j="$JOB" '$1==j{print $2}')"; local temp; temp="$(echo "$jobs" | awk -v j="$JOB" '$1!=j && $1!=""{print $1}' | tr '\n' ' ')"
  echo "PRODUCTION SCHEDULER ($JOB): ${prod:-NOT FOUND}"; echo "TEMPORARY JOBS: ${temp:-none}"; [ "$prod" = PAUSED ]
}
case "${1:-}" in
  scheduler) scheduler ;;
  records)
    secret; trap forget EXIT
    echo "erasure records:"; task '{"task":"erasure_records"}'
    echo 'Expected: "ok":true,"store":"available","pending":0 and HTTP 200. "written" is the number of records written now (10 on the first call after 22 Dec). HTTP 400: the remediation is not deployed.' ;;
  events)
    secret; trap forget EXIT
    echo "email provider events:"; task '{"task":"email_events"}'
    echo 'Meaning: "accepted" = emails the provider accepted in the last three days; "events" = the provider'"'"'s last event for each. "provider":"not_permitted" = the provider key may send but not read (nothing is wrong with sending).' ;;
  reconcile)
    secret; trap forget EXIT
    echo "backup run:";          task '{"task":"cv_backup"}'
    echo "backup check, first:";  task '{"task":"backup_verify"}'
    echo "backup check, second:"; task '{"task":"backup_verify"}'
    echo 'Expected: every line "configured":true. The first check may answer HTTP 200 or 500 with "failed":1 and "erasure_records_rewritten" above 0 (records of earlier erasures written now); the second must show "failed":0 and "erasure_records_rewritten":0.' ;;
  start)
    scheduler || { echo "STOP: the production Scheduler job is not PAUSED"; exit 1; }
    [ -f "$SCANNER/gcp-acceptance-pump.sh" ] || { echo "STOP: gcp-acceptance-pump.sh not found in $SCANNER"; exit 1; }
    tmux kill-session -t backup 2>/dev/null; tmux send-keys -t pump C-c 2>/dev/null && sleep 25; tmux kill-session -t pump 2>/dev/null
    secret; P="$(task '{"task":"cv_backup"}')"; echo "$P"
    case "$P" in *'"configured":true'*'HTTP 200') echo "BACKUP: configured and working" ;; *) forget; echo "STOP: the backup run did not succeed; nothing was started"; exit 1 ;; esac
    : > "$LOG"
    tmux new-session -d -s backup "for i in \$(seq 1 90); do T='cv_backup backup_verify email_retry'; [ \$((i % 10)) = 2 ] && T=\"\$T upload_cleanup limits_purge retention_check\"; for t in \$T; do printf '%s %s ' \"\$(date -u +%H:%M:%S)\" \$t; curl -s -m 200 -w ' HTTP %{http_code}\n' -K '$F' -H 'Content-Type: application/json' -d \"{\\\"task\\\":\\\"\$t\\\"}\" '$URL'; done; sleep 60; done 2>&1 | tee -a '$LOG'; rm -f -- '$F'; bash"
    tmux new-session -d -s pump -c "$SCANNER" "bash gcp-acceptance-pump.sh ${2:-120} 45; bash"
    sleep 60; tmux capture-pane -p -t pump | grep -v '^$' | tail -6; echo "STARTED: scanner triggers (tmux: pump) and operator loop (tmux: backup: backup, backup check and email every minute; clean-up, limits and retention every tenth minute). Write \"targeted loop started\" to Lovable." ;;
  restore)
    [ $# -eq 4 ] || { echo "usage: bash gcp-operator.sh restore <Z> <X> <Y>"; exit 2; }; secret
    for id in "$2" "$3" "$4"; do [[ "$id" =~ ^[0-9a-f-]{36}$ ]] || { echo "STOP: not a document id: $id"; exit 2; }; done
    printf 'Z (expected restored): '; task "{\"task\":\"backup_restore\",\"document_id\":\"$2\"}" | tee -a "$LOG"
    printf 'X (expected refused):  '; task "{\"task\":\"backup_restore\",\"document_id\":\"$3\"}" | tee -a "$LOG"
    printf 'Y (expected refused):  '; task "{\"task\":\"backup_restore\",\"document_id\":\"$4\"}" | tee -a "$LOG" ;;
  stop)
    tmux send-keys -t pump C-c 2>/dev/null && sleep 25; tmux kill-session -t pump 2>/dev/null; tmux kill-session -t backup 2>/dev/null
    forget; scheduler
    if [ -s "$LOG" ]; then echo "OPERATOR LOOP: $(grep -c ' cv_backup ' "$LOG") backup runs, $(grep -c '"configured":true' "$LOG") answers configured, $(grep -c '"configured":false' "$LOG") not configured, $(grep -vc 'HTTP 200' "$LOG") answers other than HTTP 200";
      for t in email_retry upload_cleanup limits_purge retention_check; do echo "  $t: $(grep " $t " "$LOG" | grep -c '"outcome":"succeeded"') succeeded, $(grep " $t " "$LOG" | grep -c '"outcome":"failed"') failed"; done; echo "last answers:"; tail -4 "$LOG"; fi ;;
  drill) exec bash "$HERE/recovery-drill.sh" ;;
  *) sed -n '2,12p' "$0"; exit 2 ;;
esac
