#!/usr/bin/env bash
# Download the image bundle openHC's CI built for <board> at the openHC
# submodule's commit: build/openhc-bundle.sh <board> <out.zip>
set -euo pipefail
REPO=$(cd "$(dirname "$0")/.." && pwd)
BOARD=$1 OUT=$2
SHA=$(git -C "$REPO/openHC" rev-parse HEAD)
mkdir -p "$(dirname "$OUT")"
# A published openHC release of this commit: its bundles never expire.
for tag in $(gh release list -R The1TrueJoe/openHC --exclude-drafts --json tagName,isPrerelease \
        --jq '.[] | select(.tagName != "dev" and .tagName != "ci-cache") | .tagName'); do
    [ "$(gh api "repos/The1TrueJoe/openHC/commits/$tag" --jq .sha)" = "$SHA" ] || continue
    if gh release download "$tag" -R The1TrueJoe/openHC -p "openhc-$BOARD-$tag.zip" -O "$OUT" --clobber 2>/dev/null; then
        echo "openhc-$BOARD @ ${SHA:0:7} (release $tag) -> $OUT"
        exit 0
    fi
done
# openHC's dev release keeps main's newest bundle per board, with no expiry:
# use it when it was built from this commit.
DEV=$(gh release view dev -R The1TrueJoe/openHC --json assets \
    --jq ".assets[].name | select(startswith(\"openhc-$BOARD-${SHA:0:7}\"))" | head -1)
if [ -n "$DEV" ]; then
    gh release download dev -R The1TrueJoe/openHC -p "$DEV" -O "$OUT" --clobber
    echo "openhc-$BOARD @ ${SHA:0:7} (dev release) -> $OUT"
    exit 0
fi
# Else the CI run's artifact (kept 14 days).
RUN=$(gh run list -R The1TrueJoe/openHC -w images -c "$SHA" -s success -L 1 --json databaseId --jq '.[0].databaseId')
[ -n "$RUN" ] || { echo "openHC has no successful images run for $SHA, and dev has no $BOARD bundle of it" >&2; exit 1; }
T=$(mktemp -d)
gh run download "$RUN" -R The1TrueJoe/openHC -n "openhc-$BOARD" -D "$T"
f=$(find "$T" -name '*.zip' | head -1)
if [ -n "$f" ]; then mv "$f" "$OUT"; else (cd "$T" && zip -q -r "$(realpath -m "$OUT")" .); fi
rm -rf "$T"
echo "openhc-$BOARD @ ${SHA:0:7} (run $RUN) -> $OUT"
