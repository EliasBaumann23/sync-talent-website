#!/usr/bin/env bash
# Generates the FICTIONAL documents of the acceptance run (never stored in the repository or the package: the test
# document for antivirus engines would be flagged by a workstation's own antivirus).
#   bash make_fixtures.sh OUT_DIR      needs python3 with pikepdf, reportlab, fpdf2, img2pdf, pillow
set -euo pipefail; OUT="$1"; HERE="$(cd "$(dirname "$0")" && pwd)"; C="$(mktemp -d)"
MAKE="$HERE/../../../services/careers-scanner/tests/make_corpus.py"; [ -f "$MAKE" ] || MAKE="$HERE/../../../services/careers-scanner/tests/make_corpus.py"
python3 "$MAKE" "$C" >/dev/null 2>&1
mkdir -p "$OUT"
cp "$C/ok/chromium-a4.pdf" "$OUT/clean-1.pdf"; cp "$C/ok/chromium-a4-linearized.pdf" "$OUT/clean-2.pdf"; cp "$C/ok/chromium-a4-uncompressed.pdf" "$OUT/clean-3.pdf"
cp "$C/bad/javascript--openaction.pdf" "$OUT/active-content.pdf"                 # must be REJECTED by the inspection
cp "$C/malware/eicar-attached-uncompressed.pdf" "$OUT/antivirus-test.pdf"        # harmless industry test string: must be reported INFECTED
rm -rf "$C"; ls "$OUT"
