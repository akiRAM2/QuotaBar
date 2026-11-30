#!/bin/bash
set -euo pipefail
task_root="$(cd "$(dirname "$0")/.." && pwd)"
if [ ! -d "$task_root/dist/QuotaBar.app" ]; then bash "$task_root/scripts/build.sh"; fi
mkdir -p "$HOME/Applications"
if pgrep -x QuotaBar > /dev/null; then
  echo "起動中のQuotaBarをメニューから終了してから、もう一度実行してください。" >&2
  exit 1
fi
# ditto merges directories; discard the old generated bundle so removed artwork is not retained.
rm -rf "$HOME/Applications/QuotaBar.app/Contents/Resources/QuotaBar_QuotaBar.bundle"
ditto "$task_root/dist/QuotaBar.app" "$HOME/Applications/QuotaBar.app"
"$HOME/Applications/QuotaBar.app/Contents/MacOS/QuotaBar" --cleanup-legacy-bridge
open "$HOME/Applications/QuotaBar.app" --args --show
