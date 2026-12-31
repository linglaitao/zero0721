"""Reject black screens, repeated backgrounds or a failed visual restore."""
import json
from pathlib import Path
import subprocess
import sys


def samples(paths):
    if sys.platform == "darwin":
        command = ["xcrun", "--sdk", "macosx", "swift", str(Path(__file__).with_name("measure.swift"))]
        return json.loads(subprocess.check_output(command + [str(p) for p in paths]))
    # Local review of the same artifacts outside Xcode.
    from PIL import Image, ImageStat
    result = []
    for path in paths:
        with Image.open(path) as image:
            area = image.convert("RGB").resize((100, 100)).crop((42, 42, 58, 58))
            result.append(ImageStat.Stat(area).mean)
    return result


def check(root):
    files = {a["suggestedHumanReadableName"].split("_")[0]: root / a["exportedFileName"]
             for test in json.loads((root / "manifest.json").read_bytes())
             for a in test["attachments"] if a.get("suggestedHumanReadableName", "").startswith("native-")}
    names = ["night", "landscape", "fade", "dawn", "restored"]
    colors = dict(zip(names, samples([files["native-" + name] for name in names])))
    print("Suika2 screenshot center RGB", colors)
    for name in names:
        if max(colors[name]) < 15:
            raise SystemExit("No visible stage in " + name)
    def delta(a, b):
        return sum(abs(x - y) for x, y in zip(colors[a], colors[b])) / 3
    if delta("landscape", "dawn") < 12:
        raise SystemExit("No visible change after @load / @bg")
    if delta("landscape", "restored") >= delta("landscape", "dawn") * 0.6:
        raise SystemExit("Original scene did not return after quick load")


if __name__ == "__main__":
    check(Path(sys.argv[1]))
