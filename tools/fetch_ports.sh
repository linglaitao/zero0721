#!/bin/bash
# Download prebuilt native engine bundles (built by engines.yml on fixed upstream
# commits) and verify every archive against committed SHA-256 digests before unpacking.
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
tag="${PORTS_RELEASE_TAG:-engines-53140485947}"
base="${PORTS_RELEASE_BASE_URL:-https://github.com/linglaitao/zero0721/releases/download/$tag}"
manifest="tools/ports-sha256.txt"
test -s "$manifest"

for kind in "$@"; do
  case "$kind" in
    device) sdk=iphoneos; names=(krkr-device renios-device ons-device) ;;
    simulator) sdk=iphonesimulator; names=(krkr-simulator renios-simulator ons-simulator) ;;
    *) echo "Unknown port target: $kind" >&2; exit 2 ;;
  esac
  dest="build/ports/$sdk"
  stamp="$dest/.ports-sha256"
  expected=$({ for name in "${names[@]}"; do
    awk -v file="$name.tar.gz" '$2 == file || $2 == "*" file { print $1 "  " file }' "$manifest"
  done; })
  for name in "${names[@]}"; do
    echo "$expected" | grep -F "  $name.tar.gz" >/dev/null || { echo "Missing pinned digest for $name.tar.gz in $manifest" >&2; exit 1; }
  done
  if [[ -f "$stamp" && "$(cat "$stamp")" == "$expected" && -s "$dest/Frameworks/ZeroKiri.framework/ZeroKiri" \
        && -s "$dest/Frameworks/ZeroONS.framework/ZeroONS" && -s "$dest/Frameworks/AetherRenpy.framework/AetherRenpy" ]]; then
    echo "Ports already verified for $sdk"
    continue
  fi
  mkdir -p "$dest"
  tmp=$(mktemp -d "$root/build/ports-fetch.XXXXXX")
  trap 'rm -rf "$tmp"' EXIT
  for name in "${names[@]}"; do
    curl -fL --retry 4 --retry-all-errors --connect-timeout 20 --max-time 600 \
      -o "$tmp/$name.tar.gz" "$base/$name.tar.gz"
  done
  (cd "$tmp" && echo "$expected" | shasum -a 256 -c -)
  for name in "${names[@]}"; do
    tar -xzf "$tmp/$name.tar.gz" -C "$dest"
  done
  # Reparent the SDL view controller under the hosting port controller rather than
  # window.rootViewController so UIKit containment matches the visual view hierarchy.
  python3 - "$dest/Host/renpy_native_ios.mm" <<'PY'
import sys
from pathlib import Path
p = Path(sys.argv[1])
old = "[active.godot.window.rootViewController addChildViewController:controller];"
new = ("UIViewController *hostVC = [active.godot.nextResponder isKindOfClass:UIViewController.class] "
       "? (UIViewController *)active.godot.nextResponder : active.godot.window.rootViewController; "
       "[hostVC addChildViewController:controller];")
s = p.read_text('utf-8')
if old in s:
    assert s.count(old) == 1
    p.write_text(s.replace(old, new), 'utf-8')
s2 = p.read_text('utf-8')
assert new in s2
PY
  for fw in ZeroKiri ZeroONS AetherRenpy MetalANGLE; do
    chmod 755 "$dest/Frameworks/$fw.framework/$fw"
  done
  printf '%s\n' "$expected" > "$stamp"
  rm -rf "$tmp"
  trap - EXIT
  echo "Verified and unpacked native ports into $dest"
done
