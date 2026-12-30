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
command -v xcodegen || brew install xcodegen
mkdir -p build
xcodegen generate
