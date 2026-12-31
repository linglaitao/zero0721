"""Run the C engine with the same sample ZIP as the iOS UI test."""
import sys
import subprocess
from pathlib import Path
from tempfile import TemporaryDirectory
from zipfile import ZipFile
root = Path(__file__).resolve().parents[1]
cc = [str(root/'.local/zig/ziglang/zig.exe'), 'cc'] if sys.platform == "win32" else ['cc']
with TemporaryDirectory() as work:
    with ZipFile(root/'Catalog/midnight.zip') as game:
        game.extractall(work)
    Path(work,'sav').mkdir()
    exe = Path(work,'story.exe')
    subprocess.run(cc+['-std=gnu11','-DS2_HEADLESS','-O1','tools/test_suika.c','Native/Software.c',
                       'build/suika/libsuika.a','-lm','-o',str(exe)],cwd=root,check=True)
    subprocess.run([str(exe)],cwd=work,check=True,timeout=40)
