#!/usr/bin/env bash
# flutter-action uses this exact unzip invocation for the Windows SDK.
set -euo pipefail
if command -v unzip >/dev/null; then
  exit 0
fi

dir="$(cygpath -u "$RUNNER_TEMP")/modu-flutter-zip"
mkdir -p "$dir"
cat > "$dir/unzip" <<'SH'
#!/bin/bash
set -euo pipefail
if [[ $# != 5 || $1 != -q || $2 != -o || $4 != -d ]]; then
  echo 'Unsupported unzip arguments for Flutter SDK' >&2
  exit 2
fi
exec python -m zipfile -e "$3" "$5"
SH
chmod +x "$dir/unzip"
cygpath -w "$dir" >> "$GITHUB_PATH"
