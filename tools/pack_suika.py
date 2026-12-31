"""Create the optional direct-download title, outside the app's resources."""
from pathlib import Path
import json
import hashlib
from zipfile import ZipFile, ZipInfo, ZIP_DEFLATED

root = Path(__file__).resolve().parents[1] / "Catalog"
file = root / "midnight.zip"
with ZipFile(file, "w") as package:
    for name in ["game.json", "cover.jpg", "txt/init.txt", "bg/night.jpg", "bg/dawn.jpg",
                 "conf/config.txt", "font/midnight.ttf", "font/OFL.txt", "txt/dawn.txt", "bgm/air.ogg",
                 "se/contact.ogg", "cg/speech.png", "cg/name.png", "cg/next.png", "cg/option.png", "cg/selected.png"]:
        info = ZipInfo(name)
        info.compress_type = ZIP_DEFLATED
        info.external_attr = 0o100644 << 16
        package.writestr(info, (root / Path(name).name).read_bytes())
meta = json.loads((root / "game.json").read_bytes())
prefix = "/linglaitao/zero0721/main/Catalog/"
record = dict(id="midnight", title=meta["title"], original="After Midnight",
              maker="Suika2 · 零七二一", year="2026", summary=meta["summary"],
              cover="https://raw.githubusercontent.com" + prefix + "cover.jpg",
              path=prefix + file.name, digest=hashlib.sha256(file.read_bytes()).hexdigest())
(root / "index.json").write_bytes((json.dumps([record], ensure_ascii=False, indent=2) + "\n").encode())
print(file.name, file.stat().st_size, record["digest"])
