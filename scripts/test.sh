#!/bin/bash
# Usage: scripts/test.sh core|unit|ui|all|strings [only-testing-id]
# Runs tests in the iOS Simulator only. Exits nonzero if tests fail OR if zero tests ran.
set -euo pipefail

cd "$(dirname "$0")/.."
mode="${1:-all}"
only="${2:-}"
BUNDLE_ID="com.nicojan.makeroom"
LOG=$(mktemp)
trap 'rm -f "$LOG"' EXIT

# Fails when the captured log shows no test actually ran (XCTest cases or Swift Testing runs).
assert_tests_ran() {
  local total
  total=$(awk '
    /Test Case .* (passed|failed)/ { n++ }
    match($0, /Test run with [0-9]+ test/) { split(substr($0, RSTART, RLENGTH), a, " "); n += a[4] }
    END { print n + 0 }' "$LOG")
  if [ "$total" -eq 0 ]; then
    echo "test.sh: zero tests ran; treating as failure (check the only-testing id)." >&2
    exit 1
  fi
  echo "test.sh: $total test(s) ran." >&2
}

run_core() {
  local args=()
  [ -n "$only" ] && args+=(--filter "$only")
  # Pipe through tee; pipefail keeps swift test's exit status.
  (cd Packages/MakeRoomCore && swift test ${args[@]+"${args[@]}"}) 2>&1 | tee "$LOG"
  assert_tests_ran
}

# $1.. = -only-testing args (empty runs every test target)
run_xcode() {
  local dest app
  dest=$(scripts/sim-dest.sh)
  xcodegen generate --quiet
  local base=(-project MakeRoom.xcodeproj -scheme MakeRoom -destination "$dest" -derivedDataPath DerivedData)
  xcodebuild "${base[@]}" build-for-testing
  app="DerivedData/Build/Products/Debug-iphonesimulator/MakeRoom.app"
  [ -d "$app" ] || { echo "test.sh: built app not found at $app" >&2; exit 1; }
  local udid=${dest##*id=}
  # The grant only works once the app is installed; fail loudly if it does not.
  xcrun simctl install "$udid" "$app"
  xcrun simctl privacy "$udid" grant photos "$BUNDLE_ID"
  xcodebuild "${base[@]}" "$@" test-without-building 2>&1 | tee "$LOG"
  assert_tests_ran
}

only_args() {
  if [ -n "$only" ]; then echo "-only-testing:$only"; else echo "-only-testing:$1"; fi
}

case "$mode" in
  core) run_core ;;
  unit) python3 scripts/check-strings.py; python3 scripts/check-device-locks.py; run_xcode "$(only_args MakeRoomTests)" ;;
  strings) python3 scripts/check-strings.py; python3 scripts/check-device-locks.py ;;
  ui)   python3 scripts/check-device-locks.py; run_xcode "$(only_args MakeRoomUITests)" ;;
  all)  python3 scripts/check-strings.py; python3 scripts/check-device-locks.py; run_core; run_xcode ;;
  *) echo "usage: $0 core|unit|ui|all|strings [only-testing-id]" >&2; exit 2 ;;
esac
