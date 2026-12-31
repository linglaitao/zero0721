#!/bin/bash
set -euo pipefail
root=$PWD
if ! command -v nasm >/dev/null; then brew install nasm; fi
mkdir -p build/ons "$HOME/.cache/zero-ports"
cd build/ons
export VCPKG_ROOT="$PWD/vcpkg" VCPKG_DEFAULT_BINARY_CACHE="$HOME/.cache/zero-ports"
if [[ ! -f aether/abi/CMakeLists.txt ]]; then
  git init -q aether
  git -C aether remote add origin https://github.com/AetherKiri/Aether.git
  git -C aether sparse-checkout init --cone
  git -C aether sparse-checkout set abi bridge/onscripter_runtime bridge/game_hooks vcpkg packages/AetherONScripterYuri
  git -C aether fetch -q --depth 1 --filter=blob:none origin 44ebced651f8d83e7e6de7eae3041582b52bf80f
  git -C aether checkout -q FETCH_HEAD
  git -C aether submodule update --init --depth 1 -- packages/AetherONScripterYuri
fi
if [[ ! -x vcpkg/vcpkg ]]; then
  git clone -q --filter=tree:0 https://github.com/microsoft/vcpkg
  git -C vcpkg checkout -q 8e3f3fc6a0705eb7777a9cad1260ca1daf317370
  vcpkg/bootstrap-vcpkg.sh -disableMetrics
fi
arch=$(uname -m)
triplet=arm64-ios-simulator
if [[ "$arch" == x86_64 ]]; then triplet=x64-ios-simulator; fi
sdk=iphonesimulator
if [[ "${1:-}" == device ]]; then sdk=iphoneos; arch=arm64; triplet=arm64-ios; fi
cmake -S "$root/Native/Ports/ONS" -B "$sdk" -DCMAKE_SYSTEM_NAME=iOS -DCMAKE_OSX_SYSROOT="$sdk" \
 -DCMAKE_OSX_ARCHITECTURES="$arch" -DCMAKE_OSX_DEPLOYMENT_TARGET=17.0 -DCMAKE_BUILD_TYPE=Release \
 -DCMAKE_TOOLCHAIN_FILE="$VCPKG_ROOT/scripts/buildsystems/vcpkg.cmake" -DVCPKG_TARGET_TRIPLET="$triplet" \
 -DVCPKG_OVERLAY_TRIPLETS="$PWD/aether/vcpkg/triplets" -DAE_ROOT="$PWD/aether" -DBUILD_SHARED_LIBS=OFF
cmake --build "$sdk" --parallel 4
dest="$root/build/ports/$sdk"
mkdir -p "$dest/Frameworks" "$dest/PortAssets"
ditto "$PWD/$sdk/ZeroONS.framework" "$dest/Frameworks/ZeroONS.framework"
cp aether/packages/AetherONScripterYuri/LICENSE "$dest/PortAssets/OnscripterYuri.txt"
cp aether/LICENSE "$dest/PortAssets/Aether-GPL.txt"
python3 - "$root/Catalog/midnight.zip" "$dest/PortAssets" <<'PY'
import sys, zipfile, pathlib
with zipfile.ZipFile(sys.argv[1]) as z:
    pathlib.Path(sys.argv[2], "OnsFont.ttf").write_bytes(z.read("font/midnight.ttf"))
    pathlib.Path(sys.argv[2], "OnsFont-OFL.txt").write_bytes(z.read("font/OFL.txt"))
PY
echo 'CHECK ONScripterYuri runtime linked'
if [[ "$sdk" == iphonesimulator ]]; then
  app="$PWD/$sdk/ZeroONSTest.app"
  mkdir -p "$app/demo"
  unzip -q "$root/Catalog/midnight.zip" 'bg/*' 'font/*' 'se/*' -d "$app/demo"
  cp "$root/Native/Ports/ONS/demo.txt" "$app/demo/0.txt"
  codesign --force -s - "$app/Frameworks/ZeroONS.framework"
  codesign --force -s - "$app"
  bash "$root/tools/lab/launch.sh" "$app" "$root/build/lab"
  grep -q "ONS FRAME" "$root/build/lab/stderr.log"
fi
