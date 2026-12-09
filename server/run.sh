#!/usr/bin/env bash
# Starts the Aquarium Checker server and opens it in the browser.
# Usage: server/run.sh [options]   (server/run.sh --help lists them)
set -euo pipefail
cd "$(dirname "$0")"

if ! command -v dart >/dev/null 2>&1; then
  echo "Dart is not installed. On a Mac with Homebrew (https://brew.sh):" >&2
  echo "  brew install dart-sdk" >&2
  echo "Flutter includes Dart too, if you have it." >&2
  exit 1
fi

dart pub get >/dev/null
exec dart run bin/aquarium_server.dart --open "$@"
