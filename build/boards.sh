#!/usr/bin/env bash
# The boards this repo builds, one per line: every EA board openHC defines
# (board/ea/<family>/<board>/<board>_defconfig), and the HC-800.
set -euo pipefail
OPENHC_DIR="${1:-$(cd "$(dirname "$0")/.." && pwd)/openHC}"
for f in "$OPENHC_DIR"/board/ea/*/*/*_defconfig; do
    b=$(basename "$(dirname "$f")")
    [ "$(basename "$f")" = "${b}_defconfig" ] && echo "$b"
done
if [ -f "$OPENHC_DIR/board/hc800/hc800_defconfig" ]; then echo hc800; fi
