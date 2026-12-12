#!/usr/bin/env bash
# Recover packages only when their source/build inputs match the previous run.
set -euo pipefail

[[ "$REUSE_RUN_ID" =~ ^[0-9]+$ ]]
test "$REUSE_RUN_ID" != "$GITHUB_RUN_ID"

case "$MODU_BUILD_TARGETS" in
  macos-x64,macos-arm64,ios,harmony)
    rebuilding=apple
    keep_jobs=(windows-arm64 windows-x64)
    keep_targets=windows-arm64,windows-x64
    ;;
  windows-x64,windows-arm64,harmony)
    rebuilding=windows
    keep_jobs=(macos-arm64 macos-x64 ios-arm64)
    keep_targets=macos-arm64,macos-x64,ios
    ;;
  *) echo "Unsupported package reuse targets: $MODU_BUILD_TARGETS" >&2; exit 1 ;;
esac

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
      ""|ohos/*|scripts/harmony/*|.github/workflows/harmony-cloud.yml|.github/workflows/build.yaml|scripts/release/reuse_artifacts.sh|test/release_subset_test.py)
        continue ;;
      ios/*|macos/*|third_party/onnxruntime_pods/*)
        if [[ "$rebuilding" == apple ]]; then continue; fi ;;
      .github/workflows/windows-reader-diagnostic.yml|scripts/release/ensure-windows-unzip.sh)
        if [[ "$rebuilding" == windows ]]; then continue; fi ;;
    esac
    echo "Previous packages cannot be reused after changing $path" >&2
    exit 1
  done <<< "$paths"
  python3 - "$previous_sha" "$rebuilding" <<'PY'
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
checked = ['desktop', 'android', 'models', 'quality']
if sys.argv[2] == 'windows':
    checked.append('ios')
    # Only the new Windows-only setup step may differ in the shared desktop job.
    setup = """      - if: matrix.platform == 'windows'
        run: bash scripts/release/ensure-windows-unzip.sh
"""
    if setup not in previous['desktop']:
        current['desktop'] = current['desktop'].replace(setup, '', 1)
for job in checked:
    if previous[job] != current[job]:
        sys.exit(f'Previous packages cannot be reused after changing the {job} job')
PY
  echo "Verified package inputs against $previous_sha (run $REUSE_RUN_ID)"
  exit 0
fi

jobs=$(gh api --paginate --slurp "repos/$GITHUB_REPOSITORY/actions/runs/$REUSE_RUN_ID/jobs?filter=all&per_page=100" |
  jq -r '[.[].jobs[]] | group_by(.name) | map(max_by(.id))[] | select(.conclusion == "success") | .name')

platform_jobs=(android linux-arm64 linux-x64 linux-x64-appimage "${keep_jobs[@]}")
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
python3 scripts/release/validate_assets.py "$download_dir" "v$version" --targets "android,linux-arm64,linux-x64,$keep_targets"
for asset in "$download_dir"/*; do
  test ! -e "dist-release/${asset##*/}"
  mv -- "$asset" dist-release/
done
