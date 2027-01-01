"""Local checks only. An iOS build and simulator run remain separate CI gates."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import struct
import subprocess
import sys
from tempfile import TemporaryDirectory
import zipfile

from record_build import record

ROOT = Path(__file__).resolve().parents[1]
os.chdir(ROOT)
if Path(".local/pylib").is_dir():
    sys.path.insert(0, str(ROOT / ".local/pylib"))

import yaml
from tree_sitter import Language, Parser
import tree_sitter_swift

def read(name):
    return Path(name).read_text(encoding="utf8")

def project():
    spec = yaml.safe_load(read("project.yml"))
    assert spec["options"]["deploymentTarget"]["iOS"] == "17.0"
    assert spec["schemes"]["Zero0721"]["test"]["targets"] == ["ZeroTests", "ZeroUITests", "ZeroPortTests"]
    sources = spec["targets"]["Zero0721"]["sources"]
    assert all(Path(item["path"]).exists() for item in sources)
    assert len(spec["packages"]["ZIPFoundation"]["revision"]) == 40
    workflow = yaml.load(read(".github/workflows/ios.yml"), Loader=yaml.BaseLoader)
    assert re.fullmatch("[1-9][0-9]*", read("BUILD_NUMBER").strip())
    assert "cat BUILD_NUMBER" in read("tools/ipa.sh")
    ports = read("tools/ports-sha256.txt").splitlines()
    assert len(ports) == 6 and all(re.fullmatch(r"[a-f0-9]{64}  [a-z-]+\.tar\.gz", x) for x in ports)
    assert {x.split()[1] for x in ports} == {
        f"{engine}-{sdk}.tar.gz" for engine in ("krkr", "ons", "renios") for sdk in ("device", "simulator")
    }
    assert "main" in workflow["on"]["push"]["branches"]
    jobs = workflow["jobs"]
    assert set(jobs["release"]["needs"]) == {"device", "simulator", "ports"}
    assert jobs["device"]["runs-on"] == "macos-15-intel"
    assert "shasum -a 256 -c -" in read("tools/xcode.sh")
    assert "CODE_SIGNING_ALLOWED=NO" in read("tools/ipa.sh")
    assert "tools/check_ipa.py" in read("tools/ipa.sh")
    assert "xcrun xcresulttool export attachments" in read("tools/simulator.sh")
    print("PASS project, targets, CI gates")
    with TemporaryDirectory() as directory:
        history = Path(directory) / "history.md"
        history.write_text("# test\n", encoding="utf8")
        for n in ("10", "11", "11"):
            record(history, n, "a" * 40, "b" * 64)
        assert read(history).count("build-11 ·") == 1
        assert read(history).index("build-11") < read(history).index("build-10")
    print("PASS idempotent release log")

def swift():
    parser = Parser(Language(tree_sitter_swift.language()))
    files = [p for folder in ["App", "Shared", "Island", "Tests", "UITests", "PortUITests"] for p in Path(folder).rglob("*.swift")]
    for path in files:
        body = path.read_bytes()
        tree = parser.parse(body)
        def inspect(node):
            if node.is_error or node.is_missing:
                raise AssertionError(f"{path}:{node.start_point} {node.text[:100]!r}")
            if node.has_error:
                for child in node.children:
                    inspect(child)
        inspect(tree.root_node)
        source = body.decode("utf8")
        if "App" in path.parts:
            assert not re.search(r"@(?:State|FocusState)\s+var\b|@StateObject|AnyView\(", source), path
            assert not re.search(r"\btry!|\bfatalError\(", source), path
        if "Core" in path.parts:
            assert not re.search(r"ggbases|kungal|search\.so", source, re.I), path
    print(f"PASS Swift syntax ({len(files)} files, tree-sitter only), state and layer rules")

def assets():
    catalog = json.loads(read("sources.json"))
    sources = {s["id"]: s for s in catalog["sources"]}
    assert len(sources) == len(catalog["sources"])
    for src in sources.values():
        assert all(key in src for key in ("priority","status","auth","hosts","mirrors","kind","options"))
        assert all(host.startswith("https://") for host in src["hosts"] + src["mirrors"])
    assert sources["ggbases"]["options"]["nsfw"] is True
    assert sources["kungal"]["options"]["includeNSFW"] is False
    assert sources["kungal"]["options"]["defaultOff"] is True
    assert sources["ggbases"]["options"]["timeout"] == 15
    assert sources["shinnku"]["kind"] == "shinnku" and sources["csze"]["auth"] == "none"
    assert sources["touchgal"]["hosts"] == ["https://www.touchgal.pro"]
    assert sources["touchgal"]["kind"] == "touchgal" and sources["touchgal"]["auth"] == "browser"
    assert "downloadPath" not in sources["kungal"]["options"]
    assert "tools/build_archive.py" in read("project.yml")
    for pkg in Path("Vendor/Archive").glob("*.tar.xz"):
        assert hashlib.sha256(pkg.read_bytes()).hexdigest() in read("tools/build_archive.py")
    assert len(list(Path("Vendor/Archive").glob("*.tar.xz"))) == 2
    assert Path("TestData/midnight.7z").read_bytes()[:6].hex() == "377abcaf271c"
    assert Path("TestData/basic.rar").read_bytes().startswith(b"Rar!")
    assert len(json.loads(read("Assets/CoverIndex.json"))) >= 10
    native = sorted(p.name for p in Path("Native/Suika").rglob("*.c"))
    assert len(native) == 56 and native == read("Vendor/Suika/ios-sources.txt").splitlines()
    assert "SuikaRuntime()" not in read("App/EngineRuntime/Engine.swift")
    item = json.loads(read("Catalog/index.json"))[0]
    assert hashlib.sha256(Path("Catalog/midnight.zip").read_bytes()).hexdigest() == item["digest"]
    with zipfile.ZipFile("Catalog/midnight.zip") as z:
        assert z.testzip() is None
        for name in z.namelist():
            assert z.read(name) == (Path("Catalog") / Path(name).name).read_bytes()
    icon = Path("Assets/Art.xcassets/AppIcon.appiconset/Icon.png").read_bytes()
    assert struct.unpack(">II", icon[16:24]) == (1024, 1024) and icon[25] == 2
    for path in Path("Assets").rglob("Contents.json"):
        json.loads(read(path))
    assert not list(Path("Assets").glob("*.zip"))
    archive = Path("TestData/probe.zip")
    assert hashlib.sha256(archive.read_bytes()).hexdigest() in read("Tests/IntegrationTests.swift")
    with zipfile.ZipFile(archive) as z:
        assert z.testzip() is None
        assert sorted(z.namelist()) == ["Probe/cover.png", "Probe/game.json", "Probe/probe.ink.json"]
        assert z.read("Probe/probe.ink.json") == Path("TestData/probe.ink.json").read_bytes()
    assert hashlib.sha256(Path("Assets/ink.js").read_bytes()).hexdigest() == "50d93ab6ab0113566a56f3406cbef12f952c6ff60f96d8ad2bf5e3d12871b637"
    print("PASS source catalog, icon, isolated test ZIP, SHA-256 and pinned inkjs")

def tools(strict):
    if os.name == "nt" and Path(".local/zig/ziglang/zig.exe").exists():
        subprocess.run([sys.executable, "tools/build_suika.py"], check=True)
        subprocess.run([sys.executable, "tools/test_native.py"], check=True)
    skill = Path.home() / ".dsh/skills/liquid-glass/scripts/check_glass.py"
    lint = ROOT / ".local/actionlint.exe"
    actionlint = shutil.which("actionlint") or (str(lint) if lint.exists() else None)
    bash = shutil.which("bash") if os.name != "nt" else "C:/tools/PortableGit/bin/bash.exe"
    for name, command in [
        ("glass", [sys.executable, str(skill), "App", "--target", "17.0"] if skill.is_file() else None),
        ("actionlint", [actionlint, ".github/workflows/ios.yml"] if actionlint else None),
        ("shell", [bash, "-c", 'for f in tools/*.sh; do bash -n "$f" || exit 1; done'] if bash and Path(bash).exists() else None)
    ]:
        if command:
            subprocess.run(command, check=True)
            print("PASS", name)
        elif strict:
            raise RuntimeError("missing local tool: " + name)
        else:
            print("SKIP optional", name)

if __name__ == "__main__":
    if not __debug__:
        raise SystemExit("Run without -O")
    parser = argparse.ArgumentParser()
    parser.add_argument("--live", action="store_true", help="test public provider metadata over the network")
    parser.add_argument("--strict", action="store_true", help="require local linter tools")
    args = parser.parse_args()
    project()
    swift()
    assets()
    tools(args.strict)
    subprocess.run(["node", "tools/check.mjs"] + (["--live"] if args.live else []), check=True)
    print("PASS local preflight (not an Xcode build)")
