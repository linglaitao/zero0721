"""Verify the actual zip layout and app identity before publishing a build."""
import hashlib
import plistlib
import sys
from pathlib import Path
from zipfile import ZipFile

def verify(path, build):
    prefix = "Payload/Zero0721.app/"
    with ZipFile(path) as package:
        assert package.testzip() is None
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
        assert prefix + "embedded.mobileprovision" not in package.namelist()
        assert prefix + "_CodeSignature/CodeResources" not in package.namelist()
        for name in ["ink.js", "player.js", "providers.js", "CoverIndex.json", "Archive-LICENSE.md",
                     "Suika-LICENSE.md", "Suika-Dependencies.txt", "SuikaShaders.txt", "CoverFlow-LICENSE.md", "sources.json", "Assets.car", "Ink-LICENSE.md", "ZIP-LICENSE.md"]:
            assert package.getinfo(prefix + name).file_size > 0, name
        assert not any(name.lower().endswith((".zip", ".rar", ".7z", ".ink.json", ".ink", ".sha256", "appicon-source.jpg")) for name in package.namelist())
    print("Verified unsigned device IPA", build, hashlib.sha256(Path(path).read_bytes()).hexdigest())

if __name__ == "__main__":
    verify(*sys.argv[1:])
