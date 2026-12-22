#!/usr/bin/env bash
# Package 6, by-hand continuation: restores the fixture folder from the two archives that were handed to the person
# who submits by hand. make_fixtures.sh does NOT reproduce the same bytes, and the run finds each hand-submitted
# application by the checksum of its file, so the folder must hold exactly the handed-out files.
#   bash restore_fixtures.sh [archive folder, default /mnt/documents/careers] [target, default /tmp/atlas-acceptance/fixtures]
set -euo pipefail
SRC="${1:-/mnt/documents/careers}"; OUT="${2:-/tmp/atlas-acceptance/fixtures}"; T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
echo "c75fbbb5b0061a324b4edd2a2c95a05545a55e15c88fe15a88371e21fb9403fd  $SRC/acceptance-fictional-cvs-1-to-4.zip
ae743b96eb64b78ad88c2960a02e261cc626078a3bec97d614c97e52f2d3b9ff  $SRC/acceptance-fictional-cv-5-antivirus-test.zip" | sha256sum -c --quiet
unzip -q "$SRC/acceptance-fictional-cvs-1-to-4.zip" -d "$T"; unzip -q "$SRC/acceptance-fictional-cv-5-antivirus-test.zip" -d "$T"
mkdir -p "$OUT"
cp "$T/1-fictional-cv.pdf" "$OUT/clean-1.pdf"; cp "$T/2-fictional-cv.pdf" "$OUT/active-content.pdf"; cp "$T/3-fictional-cv.pdf" "$OUT/clean-2.pdf"
cp "$T/4-fictional-cv.pdf" "$OUT/clean-3.pdf"; cp "$T/5-fictional-cv-antivirus-test.pdf" "$OUT/antivirus-test.pdf"
( cd "$OUT" && echo "55bf32b95a0757452935f0a5654f735d3432e9ff531a2799d47509f8cc8799a7  clean-1.pdf
194a7ebc1cdfe1c320afd8b28d833490ebfcb1c16403e2d1855c6717bac1a4b9  active-content.pdf
bffa01d69a990e13cb493ec47a5fca4d6b8430599199fa73cf013bc9717b4d93  clean-2.pdf
cf3475b7fa4e4d72763b2a3d5c691bc00153a0597f34a7cdf87e568edd44087a  clean-3.pdf
fa2b535e1aa6709335c9f8c636d9394782c4e04e1f52e356baf7727c35851f1e  antivirus-test.pdf" | sha256sum -c --quiet )
echo "fixtures restored in $OUT: 5 files, checksums equal the handed-out documents"
