#!/bin/bash
set -euo pipefail
# Prefer an installed iPhone runtime that matches the selected SDK.
device=$(xcrun simctl list devices available -j | python3 -c '
import json, sys
groups = json.load(sys.stdin)["devices"]
candidates = [(tuple(map(int,k.split("iOS-")[-1].split("-"))),d["name"],d["udid"])
              for k,values in groups.items() if "iOS-" in k
              for d in values if d["name"].startswith("iPhone") and "SE" not in d["name"]]
print(max(candidates)[2])')
echo "Testing on $device"
xcrun simctl boot "$device" || xcrun simctl bootstatus "$device" -b
xcrun simctl bootstatus "$device" -b
mkdir -p build/shots
for appearance in light dark; do
  xcrun simctl ui "$device" appearance "$appearance"
  xcodebuild -scheme Zero0721 -project Zero0721.xcodeproj -configuration Debug \
    -derivedDataPath build/sim -destination "platform=iOS Simulator,id=$device" \
    -parallel-testing-enabled NO -resultBundlePath "build/$appearance.xcresult" test
  xcrun xcresulttool export attachments --path "build/$appearance.xcresult" --output-path "build/shots/$appearance"
done
