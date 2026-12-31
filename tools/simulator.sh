#!/bin/bash
set -euo pipefail
mkdir -p build/shots build/evidence
phase=${1:-all}
if [[ "$phase" == all ]]; then
  for step in prepare core light dark; do bash "$0" "$step"; done
  exit 0
fi
if [[ "$phase" == prepare ]]; then
  xcrun simctl list devices available -j | python3 -c '
import json, sys
groups = json.load(sys.stdin)["devices"]
phones = [(tuple(map(int,k.split("iOS-")[-1].split("-"))),d["name"],d["udid"])
          for k,values in groups.items() if "iOS-" in k
          for d in values if d["name"].startswith("iPhone") and "SE" not in d["name"]]
preferred = ["iPhone 17", "iPhone 16e", "iPhone 16", "iPhone 15"]
best = max(phones,key=lambda p:(p[0], -preferred.index(p[1]) if p[1] in preferred else -10))
print("Using",best,file=sys.stderr)
print(best[2])' > build/udid
fi
device=$(cat build/udid)
args=(-scheme Zero0721 -project Zero0721.xcodeproj -configuration Debug -derivedDataPath build/sim
      -clonedSourcePackagesDirPath "$PWD/build/SourcePackages"
      -destination "platform=iOS Simulator,id=$device" -parallel-testing-enabled NO)
if [[ "$phase" == prepare ]]; then
  xcrun simctl bootstatus "$device" -b > build/evidence/boot.txt 2>&1 &
  boot=$!
  xcodebuild "${args[@]}" build-for-testing
  wait "$boot"
  exit 0
fi
if [[ "$phase" == core ]]; then
  suite=ZeroTests
else
  suite=ZeroUITests
  xcrun simctl ui "$device" appearance "$phase"
fi
for attempt in 1 2; do
  tag="$phase-$attempt"
  result="build/$tag.xcresult"
  log="build/evidence/$tag.log"
  rc=0
  xcodebuild "${args[@]}" -only-testing:"$suite" -resultBundlePath "$result" \
    test-without-building 2>&1 | tee "$log" || rc=$?
  if [[ -d "$result" ]]; then
    xcrun xcresulttool get test-results summary --path "$result" > "build/evidence/$tag.json" || true
    xcrun xcresulttool export attachments --path "$result" --output-path "build/shots/$tag" || true
  fi
  if [[ "$phase" != core ]]; then
    container=$(xcrun simctl get_app_container "$device" app.linglaitao.zero0721 data || true)
    for ext in json wav png; do
      file="$container/Documents/suika.$ext"
      if [[ -f "$file" ]]; then
        cp "$file" "build/evidence/$tag-suika.$ext"
      fi
    done
  fi
  if [[ "$rc" == 0 ]]; then
    if [[ "$phase" != core ]]; then
      python3 tools/verify_scene.py "build/evidence/$tag-suika"
      python3 tools/verify_pixels.py "build/shots/$tag"
      test -n "$(find "build/shots/$tag" \( -iname '*.png' -o -iname '*.jpeg' -o -iname '*.jpg' -o -iname '*.heic' \) -print -quit)"
    fi
    exit 0
  fi
  if [[ "$attempt" == 1 ]] && grep -q 'Timed out waiting for AX loaded notification' "$log"; then
    echo "Retrying UI runner initialization on the booted simulator"
    xcrun simctl bootstatus "$device" -b
    continue
  fi
  exit "$rc"
done
