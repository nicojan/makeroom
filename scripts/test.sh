#!/bin/bash
# Usage: scripts/test.sh core|unit|ui|all [only-testing-id]
# Runs tests in the iOS Simulator only. Exits nonzero if anything fails.
set -euo pipefail

cd "$(dirname "$0")/.."
mode="${1:-all}"
only="${2:-}"

run_core() {
  (cd Packages/MakeRoomCore && swift test)
}

run_xcode() {
  local target="$1" dest
  dest=$(scripts/sim-dest.sh)
  xcodegen generate --quiet
  local args=(-project MakeRoom.xcodeproj -scheme MakeRoom -destination "$dest" -derivedDataPath DerivedData)
  if [ -n "$only" ]; then
    args+=("-only-testing:$only")
  else
    args+=("-only-testing:$target")
  fi
  xcodebuild "${args[@]}" test
}

case "$mode" in
  core) run_core ;;
  unit) run_xcode MakeRoomTests ;;
  ui)   run_xcode MakeRoomUITests ;;
  all)
    run_core
    scripts/sim-dest.sh >/dev/null
    xcodegen generate --quiet
    dest=$(scripts/sim-dest.sh)
    xcodebuild -project MakeRoom.xcodeproj -scheme MakeRoom -destination "$dest" -derivedDataPath DerivedData test
    ;;
  *) echo "usage: $0 core|unit|ui|all [only-testing-id]" >&2; exit 2 ;;
esac
