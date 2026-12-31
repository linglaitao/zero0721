#!/bin/bash
set -euo pipefail
mkdir -p build/lab
log="$RUNNER_TEMP/native.log"
rc=0
"$@" 2>&1 | tee "$log" || rc=$?
tail -c 180000 "$log" >build/lab/build.log
python3 - "$log" "$rc" <<'PY'
from pathlib import Path
import sys,re
lines=Path(sys.argv[1]).read_text(errors="replace").splitlines()
errors=[]
for i,l in enumerate(lines):
    if re.search(r"error:|fatal:|CMake Error|Could not|undefined symbol|Undefined symbols|No such file|failed to build|failed with|Exception:|Error:|not found|BUILD_FAILED|missing required|^FAIL ",l,re.I) and not re.search("looking for|performing test|checking for|warning:|Looking for",l,re.I):
        errors.append(' '.join(lines[i:i+3])[:490])
for l in [l for l in lines if l.startswith("CHECK ")][-5:]:
    print("::notice::"+l[:420].replace("%","%25"))
if int(sys.argv[2]):
    for l in (list(dict.fromkeys(errors))[-8:]+lines[-3:]):
        print("::error::"+l[:500].replace("%","%25"))
PY
exit "$rc"
