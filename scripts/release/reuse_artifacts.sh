#!/usr/bin/env bash
# Recover packages only when their source/build inputs match the previous run.
set -euo pipefail

[[ "$REUSE_RUN_ID" =~ ^[0-9]+$ ]]
test "$REUSE_RUN_ID" != "$GITHUB_RUN_ID"

if [[ "${1:-}" == "--verify-source" ]]; then
  manifest=$(gh api "repos/$GITHUB_REPOSITORY/actions/runs/$REUSE_RUN_ID")
  previous_sha=$(jq -er --arg repo "$GITHUB_REPOSITORY" --arg branch "$GITHUB_REF_NAME" '
    select(.path == ".github/workflows/build.yaml" and
      .head_repository.full_name == $repo and .head_branch == $branch and
      (.event == "workflow_dispatch" or .event == "push"))
    | .head_sha | select(test("^[0-9a-f]{40}$"))
  ' <<< "$manifest")
  relation=$(gh api "repos/$GITHUB_REPOSITORY/compare/$previous_sha...${GITHUB_SHA}" --jq .status)
  [[ "$relation" == ahead || "$relation" == identical ]]
  git fetch --no-tags --depth 1 origin "$previous_sha"
  paths=$(git diff --name-only --no-renames "$previous_sha" "$GITHUB_SHA")
  while IFS= read -r path; do
    case "$path" in
      ""|ios/*|macos/*|ohos/*|scripts/harmony/*|third_party/onnxruntime_pods/*|.github/workflows/harmony-cloud.yml|.github/workflows/build.yaml|scripts/release/reuse_artifacts.sh)
        ;;
      *)
        echo "Previous packages cannot be reused after changing $path" >&2
        exit 1
        ;;
    esac
  done <<< "$paths"
  python3 - "$previous_sha" <<'PY'
from pathlib import Path
import re
import subprocess
import sys

def workflow_jobs(text):
    jobs = re.split(r'^  (\w+):\n', text.split('\njobs:\n', 1)[1], flags=re.M)
    return dict(zip(jobs[1::2], jobs[2::2]))

path = '.github/workflows/build.yaml'
previous = workflow_jobs(subprocess.check_output(['git', 'show', f'{sys.argv[1]}:{path}'], text=True))
current = workflow_jobs(Path(path).read_text())
for job in ('desktop', 'android', 'models', 'quality'):
    if previous[job] != current[job]:
        sys.exit(f'Previous packages cannot be reused after changing the {job} job')
PY
  echo "Verified package inputs against $previous_sha (run $REUSE_RUN_ID)"
  exit 0
fi

jobs=$(gh api --paginate --slurp "repos/$GITHUB_REPOSITORY/actions/runs/$REUSE_RUN_ID/jobs?filter=all&per_page=100" |
  jq -r '[.[].jobs[]] | group_by(.name) | map(max_by(.id))[] | select(.conclusion == "success") | .name')

platform_jobs=(android linux-arm64 linux-x64 linux-x64-appimage windows-arm64 windows-x64)
download_dir=$(mktemp -d "$RUNNER_TEMP/modu-reused-packages.XXXXXX")
trap 'rm -rf "$download_dir"' EXIT
for job in "${platform_jobs[@]}"; do
  if ! grep -Fxq -- "$job" <<< "$jobs"; then
    echo "Run $REUSE_RUN_ID has no successful $job job" >&2
    exit 1
  fi
  gh run download "$REUSE_RUN_ID" --repo "$GITHUB_REPOSITORY" --name "modu-$job" --dir "$download_dir"
done

version=$(sed -n 's/^version: *\([^+]*\).*/\1/p' pubspec.yaml)
python3 scripts/release/validate_assets.py "$download_dir" "v$version" --targets 'android,linux-arm64,linux-x64,windows-arm64,windows-x64'
for asset in "$download_dir"/*; do
  test ! -e "dist-release/${asset##*/}"
  mv -- "$asset" dist-release/
done
