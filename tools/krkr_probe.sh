#!/bin/bash
# Isolate the engine and KAG3 from the SwiftUI game library, under a different bundle ID.
set -euo pipefail
bash tools/fetch_ports.sh simulator
out="$PWD/build/kiri-evidence"
app="$PWD/build/KiriProbe.app"
id=app.linglaitao.kiriprobe
mkdir -p "$app" "$out"
xcrun --sdk iphonesimulator clang -target "$(uname -m)-apple-ios17.0-simulator" \
  -isysroot "$(xcrun --sdk iphonesimulator --show-sdk-path)" -fobjc-arc -INative/Ports \
  tools/test-games/KiriProbe.m Native/Ports/Stage.m -framework Foundation -framework UIKit \
  -Wl,-rpath,@executable_path/Frameworks -o "$app/KiriProbe"
SRCROOT=$PWD TARGET_BUILD_DIR="$PWD/build" WRAPPER_NAME=KiriProbe.app \
  CONFIGURATION=Release PLATFORM_NAME=iphonesimulator CODE_SIGNING_ALLOWED=YES bash tools/stage_ports.sh
python3 - "$app" "$id" <<'PY'
import plistlib, sys, zipfile
from pathlib import Path
app = Path(sys.argv[1])
info = dict(CFBundleExecutable='KiriProbe', CFBundleIdentifier=sys.argv[2],
            CFBundleName='KiriProbe', CFBundlePackageType='APPL', CFBundleVersion='1',
            CFBundleShortVersionString='1.0', MinimumOSVersion='17.0', UIDeviceFamily=[1],
            CFBundleSupportedPlatforms=['iPhoneSimulator'], UILaunchScreen={},
            UISupportedInterfaceOrientations=['UIInterfaceOrientationLandscapeRight'])
(app/'Info.plist').write_bytes(plistlib.dumps(info))
with zipfile.ZipFile('build/test-games/KiriKiri.zip') as demo:
    demo.extractall(app)
with zipfile.ZipFile('Catalog/midnight.zip') as sample:
    for path, dest in [('bg/night.jpg','bgimage/night.jpg'), ('bg/dawn.jpg','bgimage/dawn.jpg'),
                       ('cg/next.png','fgimage/contact.png')]:
        (app/'data'/dest).write_bytes(sample.read(path))
(app/'data/scenario/first.ks').write_bytes(Path('Native/Ports/Kiri/first.ks').read_bytes())
PY
codesign --force --sign - "$app"
phone=$(xcrun simctl list devices available -j | python3 -c 'import json,sys; print(next(d["udid"] for k,v in json.load(sys.stdin)["devices"].items() if "iOS" in k for d in v if d["name"].startswith("iPhone")))')
xcrun simctl bootstatus "$phone" -b
trap 'xcrun simctl shutdown "$phone" || true' EXIT
xcrun simctl uninstall "$phone" "$id" 2>/dev/null || true
xcrun simctl install "$phone" "$app"
SIMCTL_CHILD_ZERO_PORT_TRACE=1 xcrun simctl launch --stdout="$out/stdout.log" --stderr="$out/stderr.log" "$phone" "$id"
sleep 24
xcrun simctl io "$phone" screenshot "$out/scene.png"
data=$(xcrun simctl get_app_container "$phone" "$id" data)
find "$data/Documents" -type f \( -name '*.kdt' -o -name '*.pcm-ok' \) > "$out/files.txt"
cp "$data/Documents/kiri.pcm-ok" "$out/"
test -s "$out/kiri.pcm-ok"
grep -q "/data0.kdt$" "$out/files.txt"
echo 'CHECK KAG3 iOS standalone mixer produced non-silent samples'
