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
