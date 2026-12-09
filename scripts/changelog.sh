#!/usr/bin/env bash
# Writes release notes in Markdown to stdout: every commit since the previous
# full release (a vX.Y.Z tag without a suffix) up to HEAD. Commits that only
# change the local web server (server/) are left out: they are not in the app.
# Usage: scripts/changelog.sh <new-tag>
set -euo pipefail

new_tag="${1:?usage: changelog.sh <new-tag>}"
prev_tag="$(git describe --tags --abbrev=0 --match 'v*' --exclude '*-*' HEAD 2>/dev/null || true)"

if [[ -n "$prev_tag" ]]; then
  range="${prev_tag}..HEAD"
  echo "## Changes since ${prev_tag}"
else
  range="HEAD"
  echo "## Changes"
fi
echo

commits="$(git log --no-merges --pretty='- %s (%h)' "$range" -- . \
  ':(exclude)server' ':(exclude).github/workflows/server.yml')"
if [[ -n "$commits" ]]; then
  echo "$commits"
else
  echo "- No changes since the previous release."
fi

cat <<NOTES

## Install on Android

1. On your phone, open this release and download \`aquarium-checker-${new_tag}.apk\`.
2. Open the file and allow installs from this source when Android asks.
3. A newer version installs over the old one and keeps your data.
NOTES
