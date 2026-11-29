#!/bin/bash
# Prints an xcodebuild destination for a booted iOS Simulator.
# Refuses anything that is not a simulator. Never touches a physical device.
# Set MAKEROOM_SIM_UDID to use a specific simulator (still validated).
# The Photos grant is NOT done here: the app must be installed first, so test.sh does it.
set -euo pipefail

pick_device() {
  # Prefer a standard iOS runtime (iOS-N-N) over exotic variants such as foldable-only ones.
  xcrun simctl list devices available -j | python3 -I -c '
import json, re, sys
data = json.load(sys.stdin)
runtimes = sorted((r for r in data["devices"] if "SimRuntime.iOS" in r), reverse=True)
standard = [r for r in runtimes if re.search(r"iOS-\d+-\d+$", r)]
for runtime in standard + [r for r in runtimes if r not in standard]:
    for d in data["devices"][runtime]:
        if d.get("isAvailable") and d["name"].startswith("iPhone"):
            print(d["udid"], d["state"])
            sys.exit(0)
sys.exit(1)
'
}

device_state() {
  xcrun simctl list devices available -j | python3 -I -c '
import json, sys
udid = sys.argv[1]
for ds in json.load(sys.stdin)["devices"].values():
    for d in ds:
        if d["udid"] == udid:
            print(d["state"])
            sys.exit(0)
sys.exit(1)' "$1"
}

create_device() {
  # Newest standard iOS runtime, and the highest-numbered "iPhone N" type it supports.
  local pair
  pair=$(xcrun simctl list runtimes available -j | python3 -I -c '
import json, re, sys
rts = [r for r in json.load(sys.stdin)["runtimes"] if r.get("isAvailable") and re.search(r"SimRuntime\.iOS-\d+-\d+$", r["identifier"])]
rt = sorted(rts, key=lambda r: r["identifier"])[-1]
phones = [t for t in rt["supportedDeviceTypes"] if t.get("productFamily") == "iPhone"]
def rank(t):
    m = re.match(r"iPhone (\d+)", t["name"])
    return int(m.group(1)) if m else -1
best = sorted(phones, key=rank)[-1]
print(best["identifier"], rt["identifier"])')
  # shellcheck disable=SC2086
  xcrun simctl create "MakeRoom-Test" $pair
}

if [ -n "${MAKEROOM_SIM_UDID:-}" ]; then
  udid="$MAKEROOM_SIM_UDID"
elif line=$(pick_device); then
  udid=${line%% *}
else
  udid=$(create_device)
fi

# Safety: the id must be an available device known to simctl (i.e. a simulator).
if ! state=$(device_state "$udid"); then
  echo "sim-dest: $udid is not an available iOS Simulator; refusing." >&2
  exit 1
fi

if [ "$state" != "Booted" ]; then
  xcrun simctl boot "$udid" >&2
  xcrun simctl bootstatus "$udid" -b >&2
fi

echo "platform=iOS Simulator,id=$udid"
