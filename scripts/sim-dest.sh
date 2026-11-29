#!/bin/bash
# Prints an xcodebuild destination for an iOS Simulator with Photos access granted.
# Refuses anything that is not a simulator. Never touches a physical device.
set -euo pipefail

BUNDLE_ID="com.nicojan.makeroom"

pick_device() {
  xcrun simctl list devices available -j | python3 -I -c '
import json, sys
data = json.load(sys.stdin)
for runtime, devices in sorted(data["devices"].items(), reverse=True):
    if "iOS" not in runtime:
        continue
    for d in devices:
        if d.get("isAvailable") and d["name"].startswith("iPhone"):
            print(d["udid"], d["state"])
            sys.exit(0)
sys.exit(1)
'
}

create_device() {
  local dtype runtime
  dtype=$(xcrun simctl list devicetypes -j | python3 -I -c '
import json, sys
t = [x for x in json.load(sys.stdin)["devicetypes"] if x["name"].startswith("iPhone")]
print(t[-1]["identifier"])')
  runtime=$(xcrun simctl list runtimes available -j | python3 -I -c '
import json, sys
r = [x for x in json.load(sys.stdin)["runtimes"] if x["identifier"].startswith("com.apple.CoreSimulator.SimRuntime.iOS") and x.get("isAvailable")]
print(r[-1]["identifier"])')
  xcrun simctl create "MakeRoom-Test" "$dtype" "$runtime"
}

if line=$(pick_device); then
  udid=${line%% *}
  state=${line##* }
else
  udid=$(create_device)
  state="Shutdown"
fi

# Safety: the id must resolve to a simulator device known to simctl.
if ! xcrun simctl list devices available -j | python3 -I -c '
import json, sys
udid = sys.argv[1]
ok = any(d["udid"] == udid for ds in json.load(sys.stdin)["devices"].values() for d in ds)
sys.exit(0 if ok else 1)' "$udid"; then
  echo "sim-dest: $udid is not an available iOS Simulator; refusing." >&2
  exit 1
fi

if [ "$state" != "Booted" ]; then
  xcrun simctl boot "$udid" >&2 || true
  xcrun simctl bootstatus "$udid" -b >&2
fi

# Grant fails if the app is not installed yet; the test run installs it, so tolerate that.
xcrun simctl privacy "$udid" grant photos "$BUNDLE_ID" >&2 || true

echo "platform=iOS Simulator,id=$udid"
