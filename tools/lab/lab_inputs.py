"""Collect a same-repository port built by a verified ancestor of this test commit."""
from pathlib import Path
import os
import sys
import subprocess
import json

repo = os.environ["GITHUB_REPOSITORY"]
target = sys.argv[1]
assert target in ("simulator", "device")
build = Path("build/binaries")
build.mkdir(exist_ok=True,parents=True)
for spec in sys.argv[2:]:
    name, run = spec.split("=")
    if name not in ("renios","ons","krkr") or not run.isdecimal():
        raise ValueError("Invalid build")
    data = json.loads(subprocess.check_output(["gh","api",f"repos/{repo}/actions/runs/{run}"]))
    assert data["head_repository"]["full_name"] == repo
    assert data["path"] == ".github/workflows/engines.yml" and data["event"] == "push"
    subprocess.run(["git","merge-base","--is-ancestor", data["head_sha"],"HEAD"],check=True)
    subprocess.run(["gh","run","download",run,"--name",f"port-{name}-{target}","-D",build],check=True)
