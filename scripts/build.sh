#!/bin/bash
set -euo pipefail
task_root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$task_root"
export CLANG_MODULE_CACHE_PATH="$task_root/.build/clang-cache"
task_version="$(cat "$task_root/VERSION")"
task_archs=("$(uname -m)")
if [ "${1:-}" = "--universal" ]; then task_archs=(arm64 x86_64); fi
for task_arch in "${task_archs[@]}"; do
  swift build -c release --arch "$task_arch" --disable-sandbox --cache-path "$task_root/.build/cache" --config-path "$task_root/.build/config" --security-path "$task_root/.build/security"
done
task_app="$task_root/dist/QuotaBar.app"
mkdir -p "$task_app/Contents/MacOS" "$task_app/Contents/Resources"
task_binaries=()
for task_arch in "${task_archs[@]}"; do
  task_binaries+=("$task_root/.build/$task_arch-apple-macosx/release/QuotaBar")
done
if [ "${#task_binaries[@]}" -gt 1 ]; then
  lipo -create "${task_binaries[@]}" -output "$task_app/Contents/MacOS/QuotaBar"
else
  cp "${task_binaries[0]}" "$task_app/Contents/MacOS/QuotaBar"
fi
rm -rf "$task_app/Contents/Resources/QuotaBar_QuotaBar.bundle"
ditto "$task_root/.build/${task_archs[0]}-apple-macosx/release/QuotaBar_QuotaBar.bundle" "$task_app/Contents/Resources/QuotaBar_QuotaBar.bundle"
cp "$task_root/scripts/Claude Login.command" "$task_app/Contents/Resources/Claude Login.command"
chmod +x "$task_app/Contents/Resources/Claude Login.command"
cat > "$task_app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>local.akiram.quotabar</string>
  <key>CFBundleName</key><string>QuotaBar</string>
  <key>CFBundleDisplayName</key><string>QuotaBar</string>
  <key>CFBundleExecutable</key><string>QuotaBar</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$task_version</string>
  <key>CFBundleVersion</key><string>19</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSHumanReadableCopyright</key><string>Local personal utility</string>
</dict></plist>
PLIST
codesign --force --sign - "$task_app"
echo "$task_app"
