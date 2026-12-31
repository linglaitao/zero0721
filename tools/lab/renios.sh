#!/bin/bash
set -euo pipefail
root=$PWD
cd build/aether
sed -i '' 's/\*common, \*extra\]/\*common, *extra, "--smoke-app"]/' tools/prepare_renpy_runtime.py
python3 tools/prepare_renpy_runtime.py ios-simulator --arch "$(uname -m)" --output "$root/build/ren"
echo "CHECK Renios 8.5.3 simulator linked"
bash "$root/tools/lab/launch.sh" "$(find "$root/build/ren" -name '*.app' -type d | head -1)" "$root/build/lab"
