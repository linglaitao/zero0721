#!/bin/bash
set -euo pipefail
mkdir -p build/shots build/evidence
phase=${1:-all}
if [[ "$phase" == all ]]; then
  for step in prepare core light dark ports; do bash "$0" "$step"; done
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
  bash tools/fetch_ports.sh simulator
  xcrun simctl bootstatus "$device" -b > build/evidence/boot.txt 2>&1 &
  boot=$!
  xcodebuild "${args[@]}" build-for-testing
  wait "$boot"
  exit 0
fi
if [[ "$phase" == core ]]; then
  suite=ZeroTests
elif [[ "$phase" == ports ]]; then
  suite=ZeroPortTests
  xcrun simctl ui "$device" appearance light
else
  suite=ZeroUITests
  xcrun simctl ui "$device" appearance "$phase"
fi
for attempt in 1 2 3; do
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
    if [[ "$phase" == ports ]]; then
      [[ -n "$container" && -d "$container" ]] || { echo "Missing app sandbox"; exit 1; }
      saves="build/evidence/port-saves-$tag"
      mkdir -p "$saves/save-dirs" "$saves/savedata-dirs" "$saves/kdt"
      zero="$container/Library/Application Support/Zero"
      if [[ -d "$zero" ]]; then
        for d in "$zero"/*.save; do
          [[ -d "$d" ]] || continue
          cp -R "$d" "$saves/save-dirs/" || true
        done
      fi
      if [[ -n "$container" && -d "$container" ]]; then
        for name in kiri.pcm-ok ons.pcm-ok renpy.sound-pos renpy.branch renpy.loaded; do
          marker=$(find "$container" -type f -name "$name" -size +0c -print -quit)
          if [[ -n "$marker" ]]; then
            cp "$marker" "$saves/$name"
            echo "$name $(cat "$marker")" | tee -a "build/evidence/runtime-$tag.txt"
          fi
        done
        n=0
        while IFS= read -r -d '' sd; do
          n=$((n + 1))
          cp -R "$sd" "$saves/savedata-dirs/savedata-$n" || true
        done < <(find "$container" -type d -name savedata -print0 2>/dev/null)
        find "$container" -type f -name '*.kdt' -print0 2>/dev/null | while IFS= read -r -d '' f; do
          cp "$f" "$saves/kdt/$(basename "$(dirname "$f")")-$(basename "$f")"
        done
      fi
      manifest="build/evidence/port-saves-$tag.txt"
      : > "$manifest"
      while IFS= read -r -d '' f; do
        size=$(stat -f%z "$f")
        digest=$(shasum -a 256 "$f" | cut -d' ' -f1)
        printf '%s  %s  %s\n' "$size" "$digest" "${f#"$saves"/}" >> "$manifest"
      done < <(find "$saves" -type f -print0)
      if [[ "$rc" != 0 ]]; then
        mkdir -p "build/evidence/crash-reports-$tag"
        ( ls -t "$HOME/Library/Logs/DiagnosticReports/"Zero0721*.ips 2>/dev/null || true ) | head -6 | while IFS= read -r ips; do
          cp "$ips" "build/evidence/crash-reports-$tag/" || true
        done
        ( xcrun simctl spawn "$device" log show --last 40m --info --style compact \
          --predicate 'process == "Zero0721" AND subsystem != "com.apple.dt.xctest"' 2>/dev/null || true ) | tail -n 4000 > "build/evidence/app-syslog-$tag.txt"
      fi
    else
      for ext in json wav png; do
        file="$container/Documents/suika.$ext"
        if [[ -f "$file" ]]; then
          cp "$file" "build/evidence/$tag-suika.$ext"
        fi
      done
    fi
  fi
  if [[ "$rc" == 0 ]]; then
    if [[ "$phase" == light || "$phase" == dark ]]; then
      python3 tools/verify_scene.py "build/evidence/$tag-suika"
      python3 tools/verify_pixels.py "build/shots/$tag"
      test -n "$(find "build/shots/$tag" \( -iname '*.png' -o -iname '*.jpeg' -o -iname '*.jpg' -o -iname '*.heic' \) -print -quit)"
    elif [[ "$phase" == ports ]]; then
      # Require real per-engine save slot files on disk, not just metadata files.
      saves="build/evidence/port-saves-$tag"
      rensave=$(find "$saves/save-dirs" -type f -name '*.save' -size +32c -print -quit)
      onssave=$(find "$saves/savedata-dirs" -type f -name 'save*.dat' -size +64c -print -quit)
      krkrsave=$(find "$saves/kdt" "$saves/save-dirs" -type f -name '*data0.kdt' -size +32c -print -quit)
      echo "Save evidence: ren='${rensave:-MISSING}' ons='${onssave:-MISSING}' krkr='${krkrsave:-MISSING}'"
      [[ -n "$rensave" && -n "$onssave" && -n "$krkrsave" ]] || exit 1
      for name in kiri.pcm-ok ons.pcm-ok renpy.sound-pos renpy.branch renpy.loaded; do
        test -s "$saves/$name" || { echo "Missing engine evidence: $name"; exit 1; }
      done
      grep -qx rightaway "$saves/renpy.branch"
      grep -qx restored "$saves/renpy.loaded"
    fi
    exit 0
  fi
  if [[ "$attempt" != 3 ]] && grep -q -E 'Timed out waiting for AX loaded notification|kAXErrorIPCTimeout|Failed to get list of active applications|dawn\.txt' "$log"; then
    echo "Restarting simulator after Accessibility IPC timeout on $phase (attempt $attempt)"
    xcrun simctl shutdown "$device" || true
    xcrun simctl boot "$device"
    xcrun simctl bootstatus "$device" -b
    if [[ "$phase" == light || "$phase" == dark ]]; then
      xcrun simctl ui "$device" appearance "$phase"
    fi
    continue
  fi
  exit "$rc"
done
