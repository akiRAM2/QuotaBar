#!/bin/bash
set -euo pipefail
task_root="$(cd "$(dirname "$0")/.." && pwd)"
task_version="$(cat "$task_root/VERSION")"
task_name="QuotaBar-v$task_version-macos-universal"
task_stage="$(mktemp -d "${TMPDIR:-/tmp}/quotabar-release.XXXXXX")"
trap 'rm -rf "$task_stage"' EXIT

bash "$task_root/scripts/build.sh" --universal
mkdir -p "$task_stage/$task_name"
ditto "$task_root/dist/QuotaBar.app" "$task_stage/$task_name/QuotaBar.app"
cp "$task_root/LICENSE" "$task_root/LICENSE-SCOPE.md" "$task_stage/$task_name/"
cp "$task_root/Sources/QuotaBar/Resources/SOURCES.md" "$task_stage/$task_name/ServiceArtwork-SOURCES.md"
cat > "$task_stage/$task_name/README.txt" <<EOF
QuotaBar v$task_version — macOS 14以降 / Apple Silicon・Intel共通

1. QuotaBar.appをApplications（または ~/Applications）へ移動して起動します。
2. 利用する公式CLI（codex / claude / agy）をインストールし、ログインしてください。
   メニューバーにマウスを乗せると、5時間・週間のリセットまでの残り時間を「あと○日○時間○分でリセット」形式で確認できます。
3. メニューバーをクリックして詳細を開きます。見出し左端の6ドット・アイコン・名前を上下にドラッグすると、カードとメニューバーの表示順を変更できます。
   Escで並び替えをキャンセルできます。見出しの右クリックからも移動できます。

アプリはアドホック署名です。Developer ID署名・Appleの公証は行っていません。
macOSに起動をブロックされた場合は、「システム設定 → プライバシーとセキュリティ」で確認してください。

使い方・CLIの準備・ソースコード:
https://github.com/akiRAM2/QuotaBar

サービスアイコン・商標はMITライセンスの対象外です。LICENSE-SCOPE.mdとServiceArtwork-SOURCES.mdを参照してください。
EOF
task_zip="$task_root/dist/$task_name.zip"
ditto -c -k --sequesterRsrc --keepParent "$task_stage/$task_name" "$task_zip"
(cd "$task_root/dist" && shasum -a 256 "$task_name.zip" > SHA256SUMS)
codesign --verify --deep --strict "$task_root/dist/QuotaBar.app"
lipo -archs "$task_root/dist/QuotaBar.app/Contents/MacOS/QuotaBar"
echo "$task_zip"
