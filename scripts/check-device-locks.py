#!/usr/bin/env python3
"""Static checks for the on-device safety locks (release checklist §3).

1. Every XCTestCase class in MakeRoomUITests skips on a physical iPhone (first line of the class body calls
   SimulatorOnly.require()), because those tests act on whatever library the device holds.
2. MakeRoomDeviceUITests taps only through DeviceGuard: no .tap(), .doubleTap(), .press(forDuration:), typeText,
   sideways swipes, pinch, rotate, adjust or coordinate taps outside DeviceGuard.swift, and it never imports Photos (the runner must not reach PhotoKit itself).
3. PhotoDeleter compiles the PhotoKit delete call out under MAKEROOM_NO_DELETE.
"""
import pathlib
import re
import sys

root = pathlib.Path(__file__).resolve().parent.parent
problems = []

classes = 0
for path in sorted((root / "MakeRoomUITests").glob("*.swift")):
    text = path.read_text()
    lines = text.splitlines()
    if re.search(r"class func setUp|func setUp\(\) async|func setUpWithError\(\) async|override func invokeTest|defaultTestSuite", text):
        problems.append(f"{path.name}: setup hook that can run before the simulator guard")
    for i, line in enumerate(lines):
        if re.match(r"\s*(final\s+)?class \w+\s*:\s*\w+", line) and not line.lstrip().startswith("//"):
            classes += 1
            nxt = lines[i + 1].strip() if i + 1 < len(lines) else ""
            if nxt != "override func setUpWithError() throws { try SimulatorOnly.require() }":
                problems.append(f"{path.name}:{i + 1}: UI test class does not start with SimulatorOnly.require()")
tests_files = sum(1 for p in (root / "MakeRoomUITests").glob("*.swift") if "func test" in p.read_text())
if classes < tests_files:
    problems.append(f"MakeRoomUITests: {classes} classes found but {tests_files} files hold tests")
yml = (root / "project.yml").read_text()
uitests = yml.split("  MakeRoomUITests:", 1)[1].split("\n  Make", 1)[0]
if "SUPPORTED_PLATFORMS: iphonesimulator" not in uitests:
    problems.append("project.yml: MakeRoomUITests is not limited to iphonesimulator")

device = root / "MakeRoomDeviceUITests"
for path in sorted(device.glob("*.swift")):
    text = path.read_text()
    if re.search(r"^\s*import\s+Photos", text, re.M):
        problems.append(f"{path.name}: imports Photos")
    if path.name == "DeviceGuard.swift":
        continue
    for n, line in enumerate(text.splitlines(), 1):
        if re.search(r"(?<!DeviceGuard)\.(tap|doubleTap|twoFingerTap|typeText)\(|\.press\(forDuration|\.swipe(Left|Right)\(|\.pinch\(|\.rotate\(|\.adjust\(|\.coordinate\(", line):
            problems.append(f"{path.name}:{n}: direct tap outside DeviceGuard: {line.strip()}")

deleter = (root / "MakeRoom/PhotoKit/PhotoDeleter.swift").read_text()
parts = deleter.split("#if MAKEROOM_NO_DELETE\n")
guarded = parts[1].split("#else", 1) if len(parts) == 2 else []
if len(guarded) != 2 or "deleteAssets" in guarded[0] or "deleteAssets" not in guarded[1] or deleter.count("deleteAssets") != 1:
    problems.append("PhotoDeleter.swift: deleteAssets is not behind #if MAKEROOM_NO_DELETE ... #else")

if problems:
    print("check-device-locks: " + str(len(problems)) + " problem(s)")
    print("\n".join(problems))
    sys.exit(1)
print(f"check-device-locks: 0 problems ({classes} simulator-only UI test classes checked)")
