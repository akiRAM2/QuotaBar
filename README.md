# QuotaBar

Codex・Claude Code・Google Antigravityの5時間／週間の使用枠を、Macのメニューバーにアイコンと短い横バーで表示するアプリです。

- 詳細画面の「使用量／残量」で、メニューバーと詳細画面の数値・バーを一緒に切り替えます。選択は再起動後も保持します。
- 警告色は残量基準です。残り25%より多ければ緑、25%以下で黄、10%以下で赤になります。
- 各サービスの見出し行に「アイコン・名前 → 表示トグル → 更新間隔 → 最終更新時刻」を配置しています。表示と自動更新は1つのスイッチでON/OFFします。更新間隔は1・5・10・30・60分から選べ、初期値はON・10分です。設定は再起動後も保持します。
- メニューバーで非表示のサービスは自動更新も停止します。再表示時は保存済みの更新間隔で自動更新を再開します。全サービスを非表示にした場合も「QB」から設定を開けます。
- 上部の更新ボタンは表示中のサービスをまとめて更新します。起動時・スリープ復帰時も、表示OFFのサービスには自動でアクセスしません。
- AntigravityはGemini枠、Claude/GPT枠など、公式CLIが返すモデル枠を選択できます。
- クリックすると残り時間、リセット日時、最終取得時刻を表示します。小さい画面ではスクロールし、画面端では位置を補正します。
- 設定からログイン時の自動起動を有効にできます。
- サービス別の設定はそれぞれのカードの見出し行に配置しています。下部にはGitHubのクレジットリンクと終了ボタンがあります。オプションメニュー、メニューバーの右クリックからもアプリを終了できます。

`—` は未取得・期限切れ、`*` は古い値・取得エラーです。取得できなかった使用枠を0%と推定しません。

## 必要な環境

- macOS 14以降
- Xcode Command Line Tools（Swift）
- 利用するサービスの公式CLIとログイン済みアカウント

Claude CLIは `claude --safe-mode --tools "" --print /usage`、Antigravity CLIは `agy --print /usage` に対応したバージョンが必要です。従量課金APIの利用額やコンテキスト使用率を表示するアプリではありません。

CodexとClaudeのCLIは、それぞれの公式手順でインストールし、ログインしてください。Antigravity CLIが必要な場合は次を実行できます。

```sh
bash scripts/setup-antigravity.sh
~/.local/bin/agy
```

Google公式インストーラーを取得し、CLIを `~/.local/bin/agy` に配置します。ブラウザでのログインとCLIの初回設定を完了してください。CLI本体はこのリポジトリに含めません。

## ビルドとインストール

```sh
bash scripts/build.sh
bash scripts/install.sh
```

インストール先は `~/Applications/QuotaBar.app` です。更新時は起動中のQuotaBarをメニューから終了してからインストールしてください。このMac向けにアドホック署名します。配布用Developer ID署名・公証は行っていません。

## 使用量の取得

- **Codex:** 公式CLIの `app-server` / `account/rateLimits/read` を使います。300分と10080分の使用枠を識別します。
- **Claude Code:** 公式CLIの非対話 `/usage` を使います。safe modeでカスタマイズを無効にし、ツールをすべて無効にした専用作業フォルダーで実行します。作業中のステータスライン出力を待つ必要はありません。CLIの表示精度に従って、使用率・リセット日時を取り込みます。
- **Antigravity:** 公式CLIの非対話 `/usage` が返す、モデル枠別の5時間・週間の残量を使います。リセット時刻が未提供の場合は推測しません。

アプリは認証トークンを取り出しません。各公式CLIが自身のログイン情報を使います。モデルに通常の質問を送って使用量を取得することもありません。各CLIとデスクトップアプリが異なるアカウントでログインしている場合、CLI側のアカウントの値になります。

使用率、リセット時刻、取得日時とAntigravityのモデル枠だけを `~/Library/Application Support/QuotaBar/` に保存します。CLIの生出力や認証情報は保存しません。以前のClaudeステータスライン連携から更新する場合は、QuotaBarが設定した連携だけを解除し、元の設定を復元します。旧設定のバックアップは保存先に残ります。

## 診断とテスト

```sh
bash scripts/test.sh
~/Applications/QuotaBar.app/Contents/MacOS/QuotaBar --diagnose
```

診断は各サービスの使用枠と接続状態を表示します。CLI未インストール・未ログイン・取得失敗の場合はエラーが表示されます。

## ライセンス

ソースコード・スクリプト・テスト・ドキュメントは [MIT License](LICENSE) です。`Sources/QuotaBar/Resources/service-*.svg` の3つのサービスアイコンと各社の商標は対象外です。MITライセンスによってアイコンの利用・再配布が許可されるわけではありません。詳しくは [LICENSE-SCOPE.md](LICENSE-SCOPE.md) を参照してください。

## ブランド素材

表示アイコンは各サービスの色と形を参照して描き直した非公式のSVGです。公式画像ファイル自体は現在のソースに同梱していません。制作方法は [SOURCES.md](Sources/QuotaBar/Resources/SOURCES.md) を参照してください。QuotaBarは個人制作の独立したユーティリティです。

## 公式資料

- [Codex App Server](https://learn.chatgpt.com/docs/app-server)
- [Claude Code CLI](https://code.claude.com/docs/en/cli-reference)
- [Antigravityの使用枠](https://antigravity.google/docs/cli/commands/usage)
- [Antigravity CLIのセットアップ](https://antigravity.google/docs/getting-started/)
