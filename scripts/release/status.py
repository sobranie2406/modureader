"""Read-only, change-only progress for a Modu GitHub Actions run."""
import argparse
import json
import subprocess
import sys
import time

REPO = "sobranie2406/modureader"


def snapshot(run):
    result = {}
    for job in run["jobs"]:
        state = job["conclusion"] or job["status"]
        if state in ("in_progress", "failure"):
            detail = next((s["name"] for s in job["steps"]
                           if (s["conclusion"] or s["status"]) == state), "")
            state += f" {detail}"
        if job["conclusion"] == "failure":
            state += f"  {job['url']}"
        result[job["name"]] = state.strip()
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("run", type=int)
    parser.add_argument("--watch", action="store_true")
    args = parser.parse_args()
    last = {}
    interval = 30
    while True:
        run = json.loads(subprocess.check_output([
            "gh", "run", "view", str(args.run), "--repo", REPO,
            "--json", "headSha,status,conclusion,jobs,url",
        ], text=True, timeout=60))
        now = snapshot(run)
        if not last or now != last or run["status"] == "completed":
            passed = sum(s == "success" for s in now.values())
            print(f"{run['headSha'][:8]} {run['conclusion'] or run['status']} {passed} passed  {run['url']}")
            for name, state in now.items():
                if state != last.get(name) and state not in ("success", "skipped"):
                    print(f"  {name}  {state}")
            interval = 30
        if not args.watch or run["status"] == "completed":
            return int(run["status"] == "completed" and run["conclusion"] != "success")
        last = now
        time.sleep(interval)
        interval = min(interval * 2, 180)


if __name__ == "__main__":
    sys.exit(main())
