"""Make a single-file offline reader with the same engine and ZIP as the app."""
import base64
from pathlib import Path

root = Path(__file__).resolve().parents[1]
html = (root / "preview/index.html").read_text(encoding="utf8")
for name in ["../Assets/ink.js", "../Assets/player.js", "story.js"]:
    script = (root / "preview" / name).read_text(encoding="utf8").replace("</script>", r"<\/script>")
    html = html.replace(f'<script src="{name}"></script>', "<script>\n" + script + "\n</script>")
for mime, name in [("image/png", "Example/July/coast.png"),
                   ("image/png", "Assets/Art.xcassets/AppIcon.appiconset/Icon.png"),
                   ("application/zip", "Assets/July.zip")]:
    data = base64.b64encode((root / name).read_bytes()).decode("ascii")
    html = html.replace("../" + name, f"data:{mime};base64,{data}")
target = root / "build/July.html"
target.parent.mkdir(exist_ok=True)
target.write_text(html, encoding="utf8")
print("Offline reader:", target)
