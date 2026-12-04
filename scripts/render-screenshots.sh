#!/bin/bash
set -euo pipefail
task_root="$(cd "$(dirname "$0")/.." && pwd)"
if [ ! -d "$task_root/dist/QuotaBar.app" ]; then bash "$task_root/scripts/build.sh"; fi
task_temp="$(mktemp -d "${TMPDIR:-/tmp}/quotabar-screenshots.XXXXXX")"
trap 'rm -rf "$task_temp"' EXIT
export CLANG_MODULE_CACHE_PATH="$task_root/.build/clang-cache"
# Compile the app's views and model into a separate documentation renderer.
# App.swift is excluded so it cannot start polling or modify the running application.
task_sources=()
for task_source in "$task_root"/Sources/QuotaBar/*.swift; do
  if [ "$(basename "$task_source")" != "App.swift" ]; then task_sources+=("$task_source"); fi
done
swiftc -parse-as-library "${task_sources[@]}" "$task_root/scripts/RenderScreenshots.swift" -o "$task_temp/render"
QUOTABAR_PREVIEW_RESOURCES="$task_root/dist/QuotaBar.app/Contents/Resources/QuotaBar_QuotaBar.bundle" \
  "$task_temp/render" "$task_root/docs/screenshots" "$@"
