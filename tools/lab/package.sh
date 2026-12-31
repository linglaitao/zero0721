#!/bin/bash
set -euo pipefail
dir=build/ports/iphonesimulator
if [[ "$2" == device ]]; then dir=build/ports/iphoneos; fi
test -d "$dir/Frameworks"
for f in "$dir"/Frameworks/*.framework; do
  exe=$(basename "$f" .framework)
  test -x "$f/$exe"
  codesign --remove-signature "$f/$exe" 2>/dev/null || true
  if [[ -d "$f/_CodeSignature" ]]; then mv "$f/_CodeSignature" "$RUNNER_TEMP/signature-$exe"; fi
  xcrun vtool -show-build "$f/$exe" | head -12
done
tar -C "$dir" -czf "build/$1-$2.tar.gz" .
