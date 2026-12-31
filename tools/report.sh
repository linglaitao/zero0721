#!/bin/bash
set -euo pipefail
log="$RUNNER_TEMP/zero-xcode.log"
if ! bash "$@" 2>&1 | tee "$log"; then
  mkdir -p build/evidence
  tail -c 250000 "$log" > build/evidence/xcode-tail.log
  python3 - "$log" <<'PY'
import sys
from pathlib import Path
lines = Path(sys.argv[1]).read_text(errors="replace").splitlines()
errors = [s for s in lines if any(x in s for x in ('error:', 'RuntimeError:', 'CMake Error', 'FAILED:', 'Assertion ', 'Undefined symbols', 'Undefined symbol:', 'AssertionError', 'FileNotFoundError', 'No such file', 'undefined reference', 'fatal error', 'Traceback', 'Exception:', 'CalledProcessError:', 'in function', 'symbol(s) not found', 'note: expanded from macro')) or ' failed (' in s or 'failed -' in s or 'encountered an error' in s]
errors = [s for s in errors if 'CoreData: error' not in s and 'nw_socket' not in s]
for line in list(dict.fromkeys(errors or lines[-5:]))[:10]:
    print("::error::" + line[:900].replace("%", "%25"))
PY
  exit 1
fi
