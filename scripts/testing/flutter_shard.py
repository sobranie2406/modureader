"""Run each Flutter suite on exactly one Linux CI worker."""
from pathlib import Path
import subprocess
import sys


def shard(index, count):
    tests = sorted(Path("test").rglob("*_test.dart"))
    if not 0 <= index < count <= len(tests):
        raise ValueError("Invalid or empty Flutter test shard")
    return tests[index::count]


if __name__ == "__main__":
    files = shard(int(sys.argv[1]), int(sys.argv[2]))
    print(f"Flutter shard {sys.argv[1]} of {sys.argv[2]} ({len(files)} files)", flush=True)
    sys.exit(subprocess.call(["flutter", "test", "--no-pub", "-r", "expanded", *sys.argv[3:], *files]))
