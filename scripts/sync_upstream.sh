#!/usr/bin/env bash
# Helper for syncing new commits from upstream AndriiShramko/shramko-goggles-link into this Swift port.
# Usage:
#   bash scripts/sync_upstream.sh           # fetch upstream/main and list unmerged commits + file breakdown
#   bash scripts/sync_upstream.sh --diff    # also show diffstat per area
set -euo pipefail

UPSTREAM_URL="https://github.com/AndriiShramko/shramko-goggles-link.git"

if ! git remote get-url upstream >/dev/null 2>&1; then
    git remote add upstream "$UPSTREAM_URL"
fi

echo "== Fetching upstream/main ($UPSTREAM_URL)..."
git fetch upstream main

BASE="$(git merge-base HEAD upstream/main)"
COUNT="$(git rev-list --count HEAD..upstream/main)"

echo "== Merge base: $BASE"
echo "== New upstream commits not yet merged into HEAD: $COUNT"

if [ "$COUNT" -eq 0 ]; then
    echo "Already up to date with upstream/main."
    exit 0
fi

echo
echo "== New commits:"
git log --oneline --no-merges HEAD..upstream/main

echo
echo "== Changed areas (Python files to port vs shared assets/docs/Swift):"
git diff --name-status "$BASE..upstream/main" | awk '
    $2 ~ /^gui\/ui\/i18n\// { i18n++; next }
    $2 ~ /^mac-app\/app\// { macswift++; next }
    $2 ~ /^(goggles-mods|tools\/goggles-recv\/lvrelay)\// { cpayload++; next }
    $2 ~ /\.py$/ { py++; next }
    $2 ~ /^docs\// { docs++; next }
    { other++ }
    END {
        printf "  i18n JSONs (sync -> assets/i18n/):     %d\n", i18n
        printf "  Mac Swift files (merge directly):      %d\n", macswift
        printf "  On-goggles C payloads/sources:         %d\n", cpayload
        printf "  Python files (inspect & port to Swift):%d\n", py
        printf "  Docs:                                  %d\n", docs
        printf "  Other:                                 %d\n", other
    }
'

if [ "${1:-}" = "--diff" ]; then
    echo
    echo "== Diffstat:"
    git diff --stat "$BASE..upstream/main"
fi

echo
echo "Next steps:"
echo "  1. Sync non-Python shared files (assets/i18n/, docs/, goggles-mods/, lvrelay, mac-app Swift)."
echo "  2. Port any new Python features/fixes in orchestrator/, gui/, eyepiece-pc/ into Swift core/ + apps."
echo "  3. Record upstream/main as merge parent without restoring deleted Python files:"
echo "       git merge -s ours --no-commit upstream/main"
echo "       git add -A && git commit -s -m 'Merge upstream/main (<version>): port changes to Swift'"
