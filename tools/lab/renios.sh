#!/bin/bash
# Pinned Aether host builds the native Renios libraries with an isolated SDL2 namespace.
set -euo pipefail
root=$PWD
sdk=iphonesimulator
platform=ios-simulator
arch=$(uname -m)
if [[ "${1:-}" == device ]]; then
  sdk=iphoneos; platform=ios; arch=arm64
fi
dest="$root/build/ports/$sdk"
mkdir -p "$dest/Frameworks" "$dest/PortAssets" "$dest/Host"
cd build/aether
if [[ "$platform" == ios-simulator ]]; then
  sed -i '' 's/\*common, \*extra\]/\*common, *extra, "--smoke-app"]/' tools/prepare_renpy_runtime.py
fi
python3 tools/prepare_renpy_runtime.py "$platform" --arch "$arch" --output "$root/build/ren"
ditto "$root/build/ren/Frameworks" "$dest/Frameworks"
ditto "$root/build/ren/renpy-runtime" "$dest/renpy-runtime"
cp bridge/godot_extension/src/renpy_native{.h,_ios.mm} "$dest/Host/"
cp apps/godot_app/renpy_runtime/{host.py,embedded.py,overlay.rpy} "$dest/PortAssets/"
cp .devtools/renpy/8.5.3/source-sdk/sdk-fonts/SourceHanSansLite.ttf "$dest/PortAssets/font.ttf"
cp LICENSE "$dest/PortAssets/Aether-GPL.txt"
cp THIRD_PARTY_LICENSES.md "$dest/PortAssets/Aether-Dependencies.md"
target="$arch-apple-ios17.0"
if [[ "$platform" == ios-simulator ]]; then target="$target-simulator"; fi
xcrun clang++ -x objective-c++ -fobjc-arc -std=c++17 -target "$target" -isysroot "$(xcrun --sdk "$sdk" --show-sdk-path)" \
    -fsyntax-only -I"$dest/Host" "$root/Native/Ports/RenpyStage.mm" "$root/Native/Ports/Stage.m"
echo "CHECK Renios 8.5.3 $sdk linked"
if [[ "$platform" == ios-simulator ]]; then
  bash "$root/tools/lab/launch.sh" "$root/build/ren/RenpyNativeSmoke.app" "$root/build/lab"
  # Under concurrent macOS runner load, Python bootstrap may outlast launch.sh's fixed 26s wait.
  for extra in 1 2 3 4 5 6; do
    if grep -q RENPY_IOS_SMOKE_OK "$root/build/lab/stderr.log"; then break; fi
    sleep 15
  done
  grep -q RENPY_IOS_SMOKE_OK "$root/build/lab/stderr.log"
fi
