"""Run named Modu tests locally. Keep complete logs out of the chat."""
import argparse
from concurrent.futures import ThreadPoolExecutor
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time

ROOT = Path(__file__).resolve().parents[2]


def plan(files, full=False):
    flutter, python, node = [], [], []
    for file in dict.fromkeys(files):
        path = Path(file).resolve()
        name = path.relative_to(ROOT).as_posix()
        if not path.is_file():
            raise ValueError(f"Missing test: {name}")
        if name.startswith("test/") and name.endswith("_test.dart"):
            flutter.append(name)
        elif name.startswith("test/") and name.endswith("_test.py"):
            python.append(path.stem)
        elif name.endswith((".test.mjs", ".test.cjs")):
            node.append(name)
        else:
            raise ValueError(f"Pass a test file, not a source file: {name}")
    if full or flutter:
        yield "flutter", ["flutter", "test", "--no-pub", "-r", "expanded", *flutter]
    if full or python:
        args = ["discover", "-s", "test", "-p", "*_test.py"] if full else python
        yield "python", [sys.executable, "-m", "unittest", *args]
    if full:
        node = [str(p.relative_to(ROOT)) for p in sorted((ROOT / "test").glob("*.test.*js"))]
        node.append("scripts/community/qq-bot.test.mjs")
    if node:
        yield "node", ["node", "--test", *node]


def run(task, folder):
    name, command = task
    log = folder / f"{name}.log"
    env = os.environ.copy()
    if name == "python":
        env["PYTHONPATH"] = os.pathsep.join([str(ROOT / "test"), env.get("PYTHONPATH", "")])
    if name == "node":
        for key in ("MODU_READER_NODE_MODULES", "MODU_JSDOM_ROOT"):
            env.setdefault(key, str(ROOT / "build/js-tests"))
    start = time.monotonic()
    with log.open("wb") as out:
        try:
            code = subprocess.run(command, cwd=ROOT, env=env, stdout=out, stderr=subprocess.STDOUT).returncode
        except OSError as exc:
            out.write(str(exc).encode())
            code = 1
    print(f"{name} {'FAIL' if code else 'OK'} {time.monotonic()-start:.1f}s  {log}", flush=True)
    if code:
        lines = log.read_text(errors="replace").splitlines()
        errors = [s for s in lines if any(mark in s for mark in ("[E]", "Error:", "FAIL:", "ERROR:", "✖"))]
        print("\n".join(s[:200] for s in (errors[:6] or lines[-6:])))
    return code


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("files", nargs="*")
    parser.add_argument("--full", action="store_true", help="Flutter, Python and JavaScript suites")
    args = parser.parse_args()
    if args.full == bool(args.files):
        parser.error("Choose either named test files or --full")
    try:
        tasks = list(plan(args.files, args.full))
    except ValueError as exc:
        parser.error(str(exc))
    logs = ROOT / "build/checks"
    logs.mkdir(parents=True, exist_ok=True)
    folder = Path(tempfile.mkdtemp(dir=logs))
    with ThreadPoolExecutor(max_workers=len(tasks)) as pool:
        codes = list(pool.map(lambda task: run(task, folder), tasks))
    return int(any(codes))


if __name__ == "__main__":
    sys.exit(main())
