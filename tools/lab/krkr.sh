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
d['cmake']['plugins']=['menu','KAGParserEx','json']
d['assetPack']['sources'][0]['from']='${KRKRZ_BASE}/krkrz_dev/script/KAG3/data'
json.dump(d,open(p,'w'))
PY
python3 "$root/Native/Ports/Kiri/sample.py" ../krkrz_dev/script/KAG3
make configure SDK=simulator CONFIG=Release
echo "CHECK configured KiriKiri Z with static SDL3 and plugins"
xcodebuild -project build/ios/simulator-$(uname -m)/krkrz_ios.xcodeproj -target krkrz -configuration Release -sdk iphonesimulator -arch "$(uname -m)" CODE_SIGNING_ALLOWED=NO build
echo "CHECK KiriKiri Z simulator linked"
bash "$root/tools/lab/launch.sh" "$(find "$PWD/build" -name 'krkrz.app' -type d | head -1)" "$root/build/lab"
