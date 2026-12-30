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
        assert str(info["CFBundleVersion"]) == build
        assert info["MinimumOSVersion"].split(".")[0] == "17"
        assert info["CFBundleSupportedPlatforms"] == ["iPhoneOS"]
        assert "UIInterfaceOrientationLandscapeLeft" in info["UISupportedInterfaceOrientations"]
        assert package.getinfo(prefix + info["CFBundleExecutable"]).file_size > 100_000
        assert prefix + "embedded.mobileprovision" not in package.namelist()
        assert prefix + "_CodeSignature/CodeResources" not in package.namelist()
        for name in ["ink.js", "player.js", "providers.js", "July.zip", "July.sha256", "coast.png",
                     "sources.json", "Assets.car", "Ink-LICENSE.md", "ZIP-LICENSE.md"]:
            assert package.getinfo(prefix + name).file_size > 0, name
        assert hashlib.sha256(package.read(prefix + "July.zip")).hexdigest() == package.read(prefix + "July.sha256").decode().strip()
    print("Verified unsigned device IPA", build, hashlib.sha256(Path(path).read_bytes()).hexdigest())

if __name__ == "__main__":
    verify(*sys.argv[1:])
