"""Verify the actual zip layout and app identity before publishing a build."""
import hashlib
import plistlib
import sys
from pathlib import Path
from zipfile import ZipFile

def verify(path, build, engine_dir=None):
    prefix = "Payload/Zero0721.app/"
    with ZipFile(path) as package:
        assert package.testzip() is None
        names = package.namelist()
        info = plistlib.loads(package.read(prefix + "Info.plist"))
        assert info["CFBundleIdentifier"] == "app.linglaitao.zero0721"
        assert info["NSSupportsLiveActivities"] is True
        widget = prefix + "PlugIns/DownloadIsland.appex/"
        extension = plistlib.loads(package.read(widget + "Info.plist"))
        assert extension["CFBundleIdentifier"] == info["CFBundleIdentifier"] + ".island"
        assert extension["NSExtension"]["NSExtensionPointIdentifier"] == "com.apple.widgetkit-extension"
        assert str(extension["CFBundleVersion"]) == build
        assert package.getinfo(widget + extension["CFBundleExecutable"]).file_size > 0
        assert str(info["CFBundleVersion"]) == build
        assert info["MinimumOSVersion"].split(".")[0] == "17"
        assert info["CFBundleSupportedPlatforms"] == ["iPhoneOS"]
        assert "UIInterfaceOrientationLandscapeLeft" in info["UISupportedInterfaceOrientations"]
        assert package.getinfo(prefix + info["CFBundleExecutable"]).file_size > 100_000
        assert prefix + "embedded.mobileprovision" not in names
        assert prefix + "_CodeSignature/CodeResources" not in names
        for name in ["ink.js", "player.js", "providers.js", "CoverIndex.json", "Archive-LICENSE.md",
                     "Suika-LICENSE.md", "Suika-Dependencies.txt", "SuikaShaders.txt", "CoverFlow-LICENSE.md", "sources.json", "Assets.car", "Ink-LICENSE.md", "ZIP-LICENSE.md"]:
            assert package.getinfo(prefix + name).file_size > 0, name
        # The three native engines must actually ship in the device IPA, not just be
        # mentioned by format detection. User re-signing signs these frameworks too.
        for runtime in [
            "Frameworks/ZeroKiri.framework/ZeroKiri",
            "Frameworks/ZeroONS.framework/ZeroONS",
            "Frameworks/AetherRenpy.framework/AetherRenpy",
            "Frameworks/MetalANGLE.framework/MetalANGLE",
            "renpy-runtime/renpy.py",
            "PortAssets/font.ttf", "PortAssets/host.py", "PortAssets/embedded.py", "PortAssets/overlay.rpy",
            "PortAssets/KiriFonts/fonts.json", "PortAssets/KiriFonts/fonts/notosansjp-regular.otf",
            "config.cf", "messages.json", "SysInitScript.tjs",
        ]:
            assert package.getinfo(prefix + runtime).file_size > 0, runtime
            if runtime.startswith("Frameworks/"):
                binary = package.read(prefix + runtime)
                digest = hashlib.sha256(binary).hexdigest()
                if engine_dir is not None:
                    source = Path(engine_dir, runtime)
                    assert hashlib.sha256(source.read_bytes()).hexdigest() == digest, runtime
                print("Embedded", runtime, len(binary), digest)
        assert not any(name.startswith(prefix + "PortSamples/") for name in names)
        # Ren'Py's own common modules under renpy-runtime/renpy ship precompiled .rpyc.
        assert not any(name.lower().endswith(".rpyc") and not name.startswith(prefix + "renpy-runtime/renpy/") for name in names)
        assert not any(name.lower().endswith((".zip", ".rar", ".7z", ".ink.json", ".ink", ".sha256", "appicon-source.jpg", ".nsa", "nscript.dat")) for name in names)
    print("Verified unsigned device IPA with native engines", build, hashlib.sha256(Path(path).read_bytes()).hexdigest())

if __name__ == "__main__":
    verify(*sys.argv[1:])
