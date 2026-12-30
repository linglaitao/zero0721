#!/bin/bash
set -euo pipefail
xc=$(python3 -c '
from pathlib import Path
import re
apps = list(Path("/Applications").glob("Xcode_26*.app"))
print(max(apps,key=lambda p: tuple(map(int,re.findall(r"\d+",p.name)))) if apps else "/Applications/Xcode.app")')
sudo xcode-select -s "$xc/Contents/Developer"
xcodebuild -version
test "$(xcrun --sdk iphoneos --show-sdk-version | cut -d. -f1)" -ge 26
mkdir -p build
if [[ -n "${RUNNER_TEMP:-}" ]]; then
  zip="$RUNNER_TEMP/xcodegen.zip"
  curl -fL --retry 3 --max-time 90 -o "$zip" \
    https://github.com/yonaskolb/XcodeGen/releases/download/2.49.1/xcodegen.zip
  echo "85a9fc411a8d0c1679093b9cd56f6cc4d6b360758eb8a0819cc730e10730f63b  $zip" | shasum -a 256 -c -
  unzip -qo "$zip" -d "$RUNNER_TEMP"
  export PATH="$RUNNER_TEMP/xcodegen/bin:$PATH"
fi
xcodegen generate
