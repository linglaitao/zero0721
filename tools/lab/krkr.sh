#!/bin/bash
set -euo pipefail
root=$PWD
if ! command -v nasm >/dev/null; then brew install nasm; fi
mkdir -p build/kr "$HOME/.cache/zero-ports"
cd build/kr
export KRKRZ_BASE="$PWD" VCPKG_ROOT="$PWD/vcpkg"
export VCPKG_DEFAULT_BINARY_CACHE="$HOME/.cache/zero-ports"
checkout() {
  git init -q "$1"
  git -C "$1" fetch -q --depth 1 "https://github.com/$2.git" "$3"
  git -C "$1" checkout -q FETCH_HEAD
}
checkout krkrz_ios wamsoft/krkrz_ios 405d1d237cf6f7c63f92d3166ba0f792432db121
checkout krkrz_dev wamsoft/krkrz_dev 59fd0847b080633ed29748f36ded02e1b18a0185
git -C krkrz_dev submodule update --init --jobs 6 --depth 1 -- src/core script/KAG3 src/plugins/{KAGParserEx,menu,ncbind,simplebinder,tp_stub,json}
git -C krkrz_dev/src/core submodule update --init --recursive --depth 1 --jobs 6
git clone -q --filter=tree:0 https://github.com/microsoft/vcpkg
git -C vcpkg checkout -q 8e3f3fc6a0705eb7777a9cad1260ca1daf317370
vcpkg/bootstrap-vcpkg.sh -disableMetrics
cd krkrz_ios
python3 - <<'PY'
import json
p='ios-config.json'
d=json.load(open(p))
d.update(deploymentTarget='17.0',repl=False,a11y=False,elements=False)
# menu plugin is Windows-only (Main.cpp/WindowMenu.h include <windows.h>); exclude on iOS.
d['cmake']['plugins']=['KAGParserEx','json']
d['assetPack']['sources'][0]['from']='${KRKRZ_BASE}/krkrz_dev/script/KAG3/data'
json.dump(d,open(p,'w'))
PY
python3 "$root/Native/Ports/Kiri/sample.py" ../krkrz_dev/script/KAG3
sdk=iphonesimulator
platform=simulator
arch=$(uname -m)
if [[ "${1:-}" == device ]]; then sdk=iphoneos; platform=device; arch=arm64; fi
out="build/ios/$platform-$arch"
export CMAKE_POLICY_VERSION_MINIMUM=3.5
flags="-DCMAKE_POLICY_VERSION_MINIMUM=3.5 -DZERO_KIRI_PORT=$root/Native/Ports/Kiri"
compile() {
  make configure SDK="$platform" CONFIG=Release CMAKEOPT="$flags"
  echo "CHECK configured KiriKiri Z with static SDL3 and plugins"
  xcodebuild -project "$out/krkrz_ios.xcodeproj" -target "$1" -configuration Release -sdk "$sdk" -arch "$arch" CODE_SIGNING_ALLOWED=NO build
}
if [[ "$platform" == simulator ]]; then
  compile krkrz
  app=$(find "$PWD/$out" -name 'krkrz.app' -type d | head -1)
  test -f "$app/data/startup.tjs"
  bash "$root/tools/lab/launch.sh" "$app" "$root/build/lab"
fi
python3 "$root/Native/Ports/Kiri/embed.py" ../krkrz_dev/src/core
compile ZeroKiri
dest="$root/build/ports/$sdk"
mkdir -p "$dest/Frameworks" "$dest/PortAssets"
fw=$(find "$PWD/$out" -name ZeroKiri.framework -type d | head -1)
test -f "$fw/ZeroKiri"
ditto "$fw" "$dest/Frameworks/ZeroKiri.framework"
cp ../krkrz_dev/src/core/LICENSE "$dest/PortAssets/KiriKiri-Z.txt"
cp LICENSE "$dest/PortAssets/KiriKiri-iOS.txt"
mkdir -p "$dest/Samples"
ditto ../krkrz_dev/script/KAG3/data "$dest/Samples/Observatory"
echo "CHECK static KiriKiri Z engine+SDL3 in ZeroKiri.framework"
