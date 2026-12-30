"""Append a verified CI build. Never mark a local-only build as published."""
from datetime import datetime, timezone
from pathlib import Path
import re
import sys

def record(file, number, commit, digest):
    if not number.isdecimal() or not re.fullmatch("[0-9a-f]{40}", commit) or not re.fullmatch("[0-9a-f]{64}", digest):
        raise ValueError("invalid build record")
    title = f"## build-{number} · {commit[:8]} · 已打包（unsigned）"
    text = file.read_text(encoding="utf8")
    if title in text:
        return
    head, body = text.split("\n", 1)
    date = datetime.now(timezone.utc).date()
    entry = (f"{title}\n\n{date} UTC · [Release](https://github.com/linglaitao/zero0721/releases/tag/build-{number})"
             f" · SHA-256 `{digest}`\n\n")
    file.write_text(head + "\n\n" + entry + body.lstrip(), encoding="utf8")

if __name__ == "__main__":
    record(Path("更新清单.md"), *sys.argv[1:])
