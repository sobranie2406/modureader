"""Restore the portable WPE SDK only from a matching, published Modu build."""
import argparse
import json
import os
from pathlib import Path
import platform
import re
import subprocess
import tarfile
import tempfile

from build_appimage_wpe import PATCH, check_install

ROOT = Path(__file__).resolve().parent
REPO = "sobranie2406/modureader"


def api(path):
    return json.loads(subprocess.check_output(
        ["gh", "api", f"repos/{REPO}/{path}"], text=True, timeout=15))


def published_packages_passed(run):
    if run["conclusion"] == "success":
        return True
    if run["conclusion"] != "failure":
        return False
    # A failed announcement runs after publication. Never reuse failed builds.
    result = api(f"actions/runs/{run['id']}/jobs?per_page=100")
    jobs = result["jobs"]
    if result["total_count"] != len(jobs):
        return False
    passed = {job["name"] for job in jobs if job["conclusion"] == "success"}
    failed = {job["name"] for job in jobs if job["conclusion"] == "failure"}
    return ({"linux-x64-appimage", "release"} <= passed
            and bool(failed) and failed <= {"notify-qq / announce", "notify-telegram / announce"}
            and all(job["conclusion"] in ("success", "skipped", "failure") for job in jobs))


def find_release_sdk(name):
    """Only a successful package run at the exact stable tag may supply code."""
    if os.environ.get("GITHUB_REPOSITORY") != REPO:
        return
    tag = api("releases/latest")["tag_name"]
    if not re.fullmatch(r"v\d+\.\d+\.\d+", tag):
        return
    ref = api(f"git/ref/tags/{tag}")["object"]
    if ref["type"] != "commit" or not re.fullmatch(r"[a-f0-9]{40}", ref["sha"]):
        return
    runs = api(f"actions/workflows/build.yaml/runs?head_sha={ref['sha']}&status=completed&event=workflow_dispatch")
    for run in runs["workflow_runs"]:
        if (run["head_repository"]["full_name"] != REPO or run["head_sha"] != ref["sha"]
                or run["head_branch"] != f"release/{tag[1:]}" or not published_packages_passed(run)):
            continue
        items = api(f"actions/runs/{run['id']}/artifacts?name={name}")["artifacts"]
        for artifact in items:
            if (artifact["name"] == name and not artifact["expired"]
                    and re.fullmatch(r"sha256:[a-f0-9]{64}", artifact.get("digest") or "")):
                return run["id"], artifact["id"]


def compatible_host():
    info = platform.freedesktop_os_release()
    return (info.get("ID") == "ubuntu" and info.get("VERSION_ID") == "24.04"
            and platform.machine() == "x86_64"
            and "clang version 18." in subprocess.check_output(["clang-18", "--version"], text=True)
            and "LLD 18." in subprocess.check_output(["ld.lld-18", "--version"], text=True))


def restore(archive, prefix):
    if not compatible_host() or prefix.exists():
        raise ValueError("Expected a clean Ubuntu 24.04 x64 / Clang 18 / LLD 18 runner")
    with tempfile.TemporaryDirectory(dir=prefix.parent) as folder:
        staged = Path(folder) / "sdk"
        with tarfile.open(archive, "r:gz") as source:
            source.extractall(staged, filter="data")
        for original in (ROOT / "build_appimage_wpe.py", PATCH):
            recorded = staged / "share/doc/modu-wpe" / original.name
            if recorded.read_bytes() != original.read_bytes():
                raise ValueError(f"Embedded {original.name} differs")
        check_install(staged)
        env = {**os.environ, "LD_LIBRARY_PATH": str(staged / "lib"), "LC_ALL": "C"}
        for binary in ("lib/libWPEWebKit-2.0.so.1", "libexec/wpe-webkit-2.0/WPEWebProcess"):
            libs = subprocess.check_output(["ldd", staged / binary], env=env, text=True)
            if "not found" in libs:
                raise ValueError(f"Unresolved dependencies for {binary}")
        staged.rename(prefix)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    operation = parser.add_mutually_exclusive_group(required=True)
    operation.add_argument("--find")
    operation.add_argument("--restore", type=Path)
    args = parser.parse_args()
    try:
        if args.find:
            match = find_release_sdk(args.find)
            if not match:
                print("No matching WebKit archive in the last stable release")
                return
            output = f"run={match[0]}\nartifact={match[1]}"
        else:
            restore(args.restore, Path("/opt/modu-wpe"))
            print("Verified WebKit SDK, skipping compilation")
            output = "ready=true"
    except (EOFError, KeyError, OSError, ValueError, tarfile.TarError, subprocess.SubprocessError) as error:
        print(f"::warning::WebKit SDK not reusable ({type(error).__name__}). Building from source.")
        return
    with open(os.environ["GITHUB_OUTPUT"], "a") as file:
        print(output, file=file)


if __name__ == "__main__":
    main()
