#!/usr/bin/env bash
# Feasibility benchmark only (sandbox, 8 vCPU). Starts a private clamd with freshly downloaded signatures, measures
# load time and memory, scans the fictional samples, then stops it. Nothing leaves the machine except the signature download.
set -euo pipefail; W=/tmp/clam; S=${1:-/tmp/scan/samples}; mkdir -p $W/db $W/tmp
C="nix shell nixpkgs#clamav -c"
printf 'DatabaseDirectory %s/db\nDatabaseMirror database.clamav.net\nDatabaseOwner root\n' $W > $W/freshclam.conf
[ -f $W/db/main.cvd ] || $C freshclam --config-file=$W/freshclam.conf --stdout >/dev/null
cat > $W/clamd.conf <<C2
DatabaseDirectory $W/db
LocalSocket $W/clamd.sock
TemporaryDirectory $W/tmp
Foreground yes
User root
MaxThreads 2
MaxFileSize 12M
MaxScanSize 100M
StreamMaxLength 12M
MaxRecursion 12
MaxFiles 2000
MaxScanTime 45000
ConcurrentDatabaseReload no
AlertEncrypted yes
LogFile $W/clamd.log
C2
pkill -f "clamd --config-file=$W" 2>/dev/null || true; rm -f $W/clamd.sock $W/clamd.log
T0=$(date +%s.%N); $C clamd --config-file=$W/clamd.conf >/dev/null 2>&1 & 
for i in $(seq 1 600); do [ -S $W/clamd.sock ] && break; sleep 0.1; done
T1=$(date +%s.%N); PID=$(pgrep -f "clamd --config-file=$W" | tail -1)
echo "clamd ready after $(echo "$T1 - $T0" | bc) s; resident memory $(awk '/VmRSS/{print int($2/1024)}' /proc/$PID/status) MB; peak $(awk '/VmHWM/{print int($2/1024)}' /proc/$PID/status) MB"
echo "signatures: $(ls $W/db | tr '\n' ' ') ($(du -sm $W/db | cut -f1) MB on disk)"
for f in $S/*; do
 a=$(date +%s.%N); r=$($C clamdscan --config-file=$W/clamd.conf --no-summary --stream "$f" 2>&1 | sed 's/.*: //' | head -1 || true); b=$(date +%s.%N)
 printf '%-34s %10s bytes  %6.3f s  %s\n' "$(basename $f)" "$(stat -c %s $f)" "$(echo "$b - $a" | bc)" "$r"
done
echo "after scans: resident $(awk '/VmRSS/{print int($2/1024)}' /proc/$PID/status) MB; peak $(awk '/VmHWM/{print int($2/1024)}' /proc/$PID/status) MB"
kill $PID; wait 2>/dev/null || true
a=$(date +%s.%N); /usr/bin/time -f "one-shot clamscan (loads signatures each time): %e s, peak %M KB" $C clamscan --database=$W/db --no-summary $S/ok-typical-300kb.pdf 2>&1 | tail -1
