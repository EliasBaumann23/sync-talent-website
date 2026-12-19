#!/usr/bin/env bash
# Runs the focused scanner tests locally with REAL engines and FICTIONAL documents. Needs python3 with the packages of
# requirements.txt plus reportlab, fpdf2, img2pdf and pillow (fixture generation only), and ClamAV (clamd, freshclam)
# on PATH or through nix. Downloads ClamAV's public signatures (about 110 MB); sends nothing anywhere.
set -euo pipefail; HERE="$(cd "$(dirname "$0")" && pwd)"; W=${SCANNER_TEST_DIR:-/tmp/scanwork}; mkdir -p "$W/db"
if command -v clamd >/dev/null; then CLAMD=$(command -v clamd); FRESH=$(command -v freshclam); else set -- $(nix shell nixpkgs#clamav -c sh -c 'command -v clamd; command -v freshclam'); CLAMD=$1; FRESH=$2; fi
printf 'DatabaseDirectory %s/db\nDatabaseMirror database.clamav.net\n%s' "$W" "$([ "$(id -u)" = 0 ] && echo 'DatabaseOwner root')" > "$W/freshclam.conf"
"$FRESH" --config-file="$W/freshclam.conf" --stdout | tail -3
rm -rf "$W/corpus"; python3 "$HERE/make_corpus.py" "$W/corpus"
python3 "$HERE/run_tests.py" "$W/corpus" "$W/db" --clamd "$CLAMD" --freshclam "$FRESH"
