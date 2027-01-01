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
git -C krkrz_dev submodule update --init --jobs 6 --depth 1 -- src/core script/KAG3 src/plugins/{KAGParserEx,ncbind,simplebinder,tp_stub,json}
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
# menu plugin upstream is Windows-only (<windows.h>); Compat.cpp registers a static menu stub.
d['cmake']['plugins']=['KAGParserEx','json','iosconfig']
d['assetPack']['sources'][0]['from']='${KRKRZ_BASE}/krkrz_dev/script/KAG3/data'
json.dump(d,open(p,'w'))
PY
# Embed host port and patch core into a static library once; build only ZeroKiri.framework.
python3 "$root/Native/Ports/Kiri/embed.py" ../krkrz_dev/src/core
sdk=iphonesimulator
platform=simulator
arch=$(uname -m)
if [[ "${1:-}" == device ]]; then sdk=iphoneos; platform=device; arch=arm64; fi
out="build/ios/$platform-$arch"
export CMAKE_POLICY_VERSION_MINIMUM=3.5
flags="-DCMAKE_POLICY_VERSION_MINIMUM=3.5 -DCMAKE_CXX_STANDARD=20 -DCMAKE_CXX_STANDARD_REQUIRED=ON -DCMAKE_CXX_EXTENSIONS=OFF -DZERO_KIRI_PORT=$root/Native/Ports/Kiri -DKRKRZ_EMBED_BUNDLED_FONTS=ON -DKRKRZ_ENABLE_ALLOC_STATS=OFF -DKRKRZ_ENABLE_ALLOCATOR_STATS=OFF"
make configure SDK="$platform" CONFIG=Release CMAKEOPT="$flags"
echo "CHECK configured KiriKiri Z with static SDL3 and plugins"
xcodebuild -project "$out/krkrz_ios.xcodeproj" -target ZeroKiri -configuration Release -sdk "$sdk" -arch "$arch" CODE_SIGNING_ALLOWED=NO build
dest="$root/build/ports/$sdk"
mkdir -p "$dest/Frameworks" "$dest/PortAssets" "$dest/PortAssets/KiriFonts"
fw=$(find "$PWD/$out" -name ZeroKiri.framework -type d | head -1)
test -f "$fw/ZeroKiri"
ditto "$fw" "$dest/Frameworks/ZeroKiri.framework"
core=../krkrz_dev/src/core
cp "$core/data/fonts.json" "$dest/PortAssets/KiriFonts/fonts.json"
ditto "$core/data/fonts" "$dest/PortAssets/KiriFonts/fonts"
# krkrz marks resource/* for an app bundle's Resources folder, which a static
# engine library never populates. Ship them flat for .app root staging.
mkdir -p "$dest/KrkrResource"
for rf in "$core"/resource/*; do
  [ -f "$rf" ] || continue
  cp "$rf" "$dest/KrkrResource/"
done
cp "$core/licenses/texts/fonts-noto.txt" "$dest/PortAssets/KiriFonts-OFL.txt"
cp "$core/LICENSE" "$dest/PortAssets/KiriKiri-Z.txt"
cp LICENSE "$dest/PortAssets/KiriKiri-iOS.txt"
echo "CHECK static KiriKiri Z engine+SDL3 in ZeroKiri.framework"
