#!/bin/bash
set -euo pipefail
build=${GITHUB_RUN_NUMBER:-1}
bash tools/fetch_ports.sh device
xcodebuild -project Zero0721.xcodeproj -scheme Zero0721 -sdk iphoneos \
  -configuration Release -destination 'generic/platform=iOS' -derivedDataPath build/device \
  -clonedSourcePackagesDirPath "$PWD/build/SourcePackages" \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CURRENT_PROJECT_VERSION="$build" clean build
app=build/device/Build/Products/Release-iphoneos/Zero0721.app
test -x "$app/Zero0721"
mkdir -p build
stage=$(mktemp -d "$PWD/build/ipa.XXXXXX")
mkdir "$stage/Payload"
ditto "$app" "$stage/Payload/Zero0721.app"
(cd "$stage" && zip -qry Zero0721-unsigned.ipa Payload)
mv "$stage/Zero0721-unsigned.ipa" build/
python3 tools/check_ipa.py build/Zero0721-unsigned.ipa "$build"
(cd build && shasum -a 256 Zero0721-unsigned.ipa > SHA256SUMS)
