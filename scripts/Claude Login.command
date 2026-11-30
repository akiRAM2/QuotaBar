#!/bin/bash
set -euo pipefail
echo "Claude CLIへのログイン後、Claude Codeで通常どおり応答を受け取ってください。"
echo "QuotaBarの更新ボタンで、届いた使用枠を表示できます。"
for task_cli in /opt/homebrew/bin/claude /usr/local/bin/claude "$HOME/.local/bin/claude"; do
  if [ -x "$task_cli" ]; then
    "$task_cli" auth login
    echo "ログイン処理が終了しました。このウィンドウは閉じられます。"
    exit 0
  fi
done
echo "Claude CLIが見つかりません。ターミナルで claude auth login を実行してください。"
read -r -p "Enterで終了します。" task_answer
