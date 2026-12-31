"""Collect a same-repository port built by a verified ancestor of this test commit."""
from pathlib import Path
import os
import sys
import subprocess
import json


def fail(message):
    print(f"lab_inputs: {message}", file=sys.stderr)
    sys.exit(1)


repo = os.environ.get("GITHUB_REPOSITORY") or fail("GITHUB_REPOSITORY not set")
target = sys.argv[1]
if target not in ("simulator", "device"):
    fail(f"unknown target {target!r}")
build = Path("build/binaries")
build.mkdir(exist_ok=True, parents=True)
for spec in sys.argv[2:]:
    name, _, run = spec.partition("=")
    if name not in ("renios", "ons", "krkr") or not run.isdecimal():
        fail(f"invalid build spec {spec!r}")
    try:
        data = json.loads(subprocess.check_output(
            ["gh", "api", f"repos/{repo}/actions/runs/{run}"], stderr=subprocess.STDOUT))
    except subprocess.CalledProcessError as error:
        fail(f"gh api run {run} failed: {error.output.decode(errors='replace')[-500:]}")
    if data["head_repository"]["full_name"] != repo:
        fail(f"run {run} is from {data['head_repository']['full_name']}, not {repo}")
    if data["path"] != ".github/workflows/engines.yml" or data["event"] != "push":
        fail(f"run {run} path={data['path']} event={data['event']}, expected engines.yml push")
    ancestor = subprocess.run(
        ["git", "merge-base", "--is-ancestor", data["head_sha"], "HEAD"])
    if ancestor.returncode != 0:
        fail(f"run {run} head {data['head_sha']} is not an ancestor of HEAD; "
             "rebuild the port from a commit on this branch and update the run id")
    artifact = f"port-{name}-{target}"
    try:
        listing = json.loads(subprocess.check_output(
            ["gh", "api", f"repos/{repo}/actions/runs/{run}/artifacts"],
            stderr=subprocess.STDOUT))
    except subprocess.CalledProcessError as error:
        fail(f"gh api artifacts for run {run} failed: "
             f"{error.output.decode(errors='replace')[-500:]}")
    available = [a["name"] for a in listing.get("artifacts", []) if not a["expired"]]
    if artifact not in available:
        fail(f"artifact {artifact} not in run {run} (available: {available}); "
             "the port job may have failed or the artifact expired (10-day retention)")
    print(f"lab_inputs: downloading {artifact} from run {run} ({data['head_sha'][:7]})")
    download = subprocess.run(
        ["gh", "run", "download", run, "--name", artifact, "-D", str(build)])
    if download.returncode != 0:
        fail(f"gh run download {artifact} from run {run} exited {download.returncode}")
print("CHECK lab inputs collected:", sorted(p.name for p in build.iterdir()))
