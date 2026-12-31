"""Make a freely distributable KAG3 game from the project's own artwork and sound effect."""
from pathlib import Path
import zipfile
import sys
import shutil
import subprocess

base = Path(sys.argv[1])
game = base / "data"
source = Path(__file__).resolve().parent
cfg = game / "system/Config.tjs"
text = cfg.read_text("utf-8-sig").replace("ＭＳ Ｐ明朝", "Helvetica")
cfg.write_text(text, "utf8")
shutil.copy2(source / "first.ks", game / "scenario/first.ks")
shutil.copy2(base / "README.md", game / "KAG3-LICENSE.md")
with zipfile.ZipFile(source.parents[2] / "Catalog/midnight.zip") as z:
    for src, dest in [("bg/night.jpg","bgimage/night.jpg"),("bg/dawn.jpg","bgimage/dawn.jpg"),
                      ("cg/next.png","fgimage/contact.png"),("se/contact.ogg","sound/contact.ogg")]:
        target = game / dest
        target.write_bytes(z.read(src))
        if src.endswith(".jpg"):
            subprocess.run(["sips", "-z", "480", "640", target], check=True)
# Static iOS plugins are registered by their project names.
p = game / "startup.tjs"
text = p.read_text("utf-8-sig").replace('KAGParser.dll', 'KAGParserEx.dll')
p.write_text(text, "utf8")
