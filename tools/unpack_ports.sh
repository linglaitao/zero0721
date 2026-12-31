#!/bin/bash
set -euo pipefail
platform=iphonesimulator
if [[ "$1" == device ]]; then platform=iphoneos; fi
root="$PWD/build/ports/$platform"
mkdir -p "$root"
shift
for engine in "$@"; do
    file="$PWD/build/binaries/$engine-simulator.tar.gz"
    if [[ "$platform" == iphoneos ]]; then file="$PWD/build/binaries/$engine-device.tar.gz"; fi
    test -s "$file"
    tar -xzf "$file" -C "$root"
done
for f in "$root"/Frameworks/*.framework; do
    exe=$(basename "$f" .framework)
    test -x "$f/$exe"
    xcrun lipo -verify_arch arm64 "$f/$exe"
done
