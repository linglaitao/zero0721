#!/bin/bash
set -euo pipefail
src="$SRCROOT/build/ports/$PLATFORM_NAME"
app="$TARGET_BUILD_DIR/$WRAPPER_NAME"
if [[ ! -d "$src/Frameworks" ]]; then
    echo 'No external native runtime build directory. Suika2 and Ink only.'
    exit 0
fi
mkdir -p "$app/Frameworks"
for fw in "$src"/Frameworks/*.framework; do
    name=$(basename "$fw")
    target="$app/Frameworks/$name"
    ditto "$fw" "$target"
    # Prebuilt third-party/CMake bundles can omit CFBundleIdentifier or carry empty
    # version strings; Xcode's Validate step requires all of them before signing.
    python3 - "$target/Info.plist" "${name%.framework}" <<'PY'
import os, plistlib, sys
path, exe = sys.argv[1], sys.argv[2]
with open(path, 'rb') as f:
    info = plistlib.load(f)
ids = {'ZeroKiri': 'app.linglaitao.zero0721.krkr', 'ZeroONS': 'app.linglaitao.zero0721.ons',
       'AetherRenpy': 'org.aether.renpy.runtime', 'MetalANGLE': 'com.google.OpenGLES'}
info['CFBundleIdentifier'] = info.get('CFBundleIdentifier') or ids.get(exe, 'app.linglaitao.zero0721.' + exe.lower())
sdk = os.environ.get('PLATFORM_NAME', '')
if sdk in ('iphoneos', 'iphonesimulator'):
    info['CFBundleSupportedPlatforms'] = ['iPhoneOS' if sdk == 'iphoneos' else 'iPhoneSimulator']
info['CFBundleExecutable'] = exe
info['CFBundlePackageType'] = 'FMWK'
if not info.get('CFBundleVersion'):
    info['CFBundleVersion'] = '1'
if not info.get('CFBundleShortVersionString'):
    info['CFBundleShortVersionString'] = '1.0'
with open(path, 'wb') as f:
    plistlib.dump(info, f, fmt=plistlib.FMT_XML)
PY
    test -x "$target/${name%.framework}"
    if [[ "$PLATFORM_NAME" == iphonesimulator && "$CODE_SIGNING_ALLOWED" != NO ]]; then
        codesign --force --sign - "$target"
    elif [[ -n "${EXPANDED_CODE_SIGN_IDENTITY:-}" && "$CODE_SIGNING_ALLOWED" != NO ]]; then
        codesign --force --sign "$EXPANDED_CODE_SIGN_IDENTITY" "$target"
    fi
done
for folder in renpy-runtime PortAssets; do
    if [[ -d "$src/$folder" ]]; then ditto "$src/$folder" "$app/$folder"; fi
done
if [[ -d "$src/KrkrResource" ]]; then
    for rf in "$src"/KrkrResource/*; do
        [[ -f "$rf" ]] || continue
        ditto "$rf" "$app/$(basename "$rf")"
    done
fi
if [[ "$CONFIGURATION" == Debug && "$PLATFORM_NAME" == iphonesimulator ]]; then
    if [[ -d "$src/Samples" ]]; then ditto "$src/Samples" "$app/PortSamples"; fi
    if [[ -d "$src/Frameworks/ZeroONS.framework" ]]; then
        demo="$app/PortSamples/Yuri"
        mkdir -p "$demo"
        unzip -qo "$SRCROOT/Catalog/midnight.zip" 'bg/*' 'font/*' 'se/*' -d "$demo"
        cp "$SRCROOT/Native/Ports/ONS/demo.txt" "$demo/0.txt"
    fi
    if [[ -d "$src/Frameworks/AetherRenpy.framework" ]]; then
        demo="$app/PortSamples/Ren/game"
        mkdir -p "$demo"
        unzip -qo "$SRCROOT/Catalog/midnight.zip" 'bg/*' 'se/*' -d "$demo"
        cp "$src/PortAssets/font.ttf" "$demo/font.ttf"
        cp "$SRCROOT/Native/Ports/Observatory.rpy" "$demo/script.rpy"
    fi
fi
