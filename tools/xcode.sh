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
# Surface Objective-C / SDK issues before building third-party archives.
sdk=$(xcrun --sdk iphoneos --show-sdk-path)
xcrun clang -target arm64-apple-ios17.0 -isysroot "$sdk" -fmodules -fobjc-arc -DDEBUG=1 \
  -fsyntax-only Native/S2Bridge.m Native/Suika/apple/GameRenderer.m
xcrun clang -target arm64-apple-ios17.0 -isysroot "$sdk" -std=gnu11 -DS2_TRACE \
  -fsyntax-only Native/Suika/apple/aunit.c
python3 tools/prepare_test_games.py
xcodegen generate
# Fail before a costly simulator boot if a required archive is missing or the
# optional local edition was put in the build graph without the file.
for archive in KiriKiri ONS RenPy; do
  test -s "build/test-games/$archive.zip"
  grep -Fq "$archive.zip in Resources" Zero0721.xcodeproj/project.pbxproj
done
if [[ ! -s build/test-games/Narcissu.zip ]] && grep -Fq 'Narcissu.zip in Resources' Zero0721.xcodeproj/project.pbxproj; then
  echo "Unexpected reference to absent local game archive" >&2
  exit 1
fi
# Resolve Swift packages once into a shared workspace directory and reuse the
# checkout in ipa.sh and simulator.sh. GitHub clone hiccups get bounded retries.
git config --global http.version HTTP/1.1
for attempt in 1 2 3 4; do
  if xcodebuild -project Zero0721.xcodeproj -scheme Zero0721 \
      -clonedSourcePackagesDirPath "$PWD/build/SourcePackages" -resolvePackageDependencies; then
    break
  fi
  if [[ "$attempt" == 4 ]]; then
    echo "Package resolution failed after 4 attempts" >&2
    exit 1
  fi
  sleep $((attempt * 10))
done
