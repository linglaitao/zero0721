"""Build the public, reproducible import fixture (requires only Python)."""
import hashlib
import json
from pathlib import Path
import zipfile

ROOT = Path(__file__).resolve().parents[1]


def build():
    path = ROOT / 'Assets' / 'July.zip'
    with zipfile.ZipFile(path, 'w') as archive:
        for name in ['game.json', 'story.ink.json', 'coast.png']:
            item = zipfile.ZipInfo('July/' + name)
            item.create_system = 3
            item.external_attr = 0o100644 << 16
            archive.writestr(item, (ROOT / 'Example' / 'July' / name).read_bytes())
    digest = hashlib.sha256(path.read_bytes()).hexdigest()
    (ROOT / 'Assets' / 'July.sha256').write_text(digest + '\n', encoding='utf8')
    story = (ROOT / 'Example/July/story.ink.json').read_text(encoding='utf8')
    (ROOT / 'preview/story.js').write_text('const july = ' + json.dumps(story, ensure_ascii=False) + '\n', encoding='utf8')
    print(path.name, digest)


if __name__ == '__main__':
    build()
