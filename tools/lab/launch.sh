#!/bin/bash
set -euo pipefail
app="$1"
out="$2"
test -d "$app"
id=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app/Info.plist")
phone=$(xcrun simctl list devices available -j | python3 -c 'import json,sys; print(next(d["udid"] for k,v in json.load(sys.stdin)["devices"].items() if "iOS" in k for d in v if "iPhone" in d["name"]))')
xcrun simctl boot "$phone" || true
xcrun simctl bootstatus "$phone" -b
xcrun simctl install "$phone" "$app"
xcrun simctl launch --stdout="$out/stdout.log" --stderr="$out/stderr.log" "$phone" "$id"
sleep 22
xcrun simctl io "$phone" screenshot "$out/frame.png"
echo "CHECK $id $(wc -c < "$out/frame.png") screenshot bytes"
tail -15 "$out/stderr.log" || true
