# QuotaBar

> **Windows版はこちら → [akiRAM2/QuotaBar_Windows](https://github.com/akiRAM2/QuotaBar_Windows)**（Windows 11のタスクバーに表示）

Codex・Claude Code・Google Antigravityの5時間／週間の使用枠を、Macのメニューバーにアイコンと短い横バーで表示するアプリです。

**[v1.0.1をダウンロード](https://github.com/akiRAM2/QuotaBar/releases/latest)** — macOS 14以降、Apple Silicon・Intel共通。変更内容は[変更履歴](CHANGELOG.md)を参照してください。

- 詳細画面の「使用量／残量」で、メニューバーと詳細画面の数値・バーを一緒に切り替えます。選択は再起動後も保持します。
- 警告色は残量基準です。詳細画面のクレジットと終了ボタンの上にある「警告色の設定」を開くと、黄色・赤色に切り替わる割合を設定できます。初期値は黄色25%以下、赤色10%以下です。設定はメニューバーと詳細画面に共通で適用され、再起動後も保持します。
- 残量が0%と表示される使用枠は、バー全体と数値を赤く表示します。使用量表示でも同じ扱いです。赤色はWindows版と同じ、少し暗いオレンジ寄りの `#D84315` です。
- 各サービスの見出し行に「6ドットのハンドル・アイコン・名前 → 表示トグル → 更新間隔 → 最終更新時刻」を配置しています。表示と自動更新は1つのスイッチでON/OFFします。更新間隔は5・10・15・20・30・60分から選べ、初期値はON・10分です。設定は再起動後も保持します。
- ハンドル・アイコン・名前を上下にドラッグすると、カードとメニューバーの順番がリアルタイムに連動します。表示順は再起動後も保持され、非表示のサービスを再表示しても同じ位置に戻ります。Escでドラッグをキャンセルでき、見出しの右クリックからも上下に移動できます。
- メニューバーで非表示のサービスは自動更新も停止し、詳細画面ではアイコン・名前・表示トグルだけに折りたたみます。再表示時は詳細を展開し、保存済みの更新間隔で自動更新を再開します。全サービスを非表示にした場合も「QB」から設定を開けます。
- 上部の更新ボタンは表示中のサービスをまとめて更新します。起動時・スリープ復帰時も、表示OFFのサービスには自動でアクセスしません。
- AntigravityはGemini枠、Claude/GPT枠など、公式CLIが返すモデル枠を選択できます。
- メニューバーにマウスを置くと、表示中サービスの5時間・週間リセット日時だけをツールチップで確認できます。カードの表示順とAntigravityの選択枠に連動し、日時はMacのローカル時刻で表示します。未取得・時刻未提供・リセット済みの場合は、その状態を表示します。
- クリックすると残り時間、リセット日時、最終取得時刻を表示します。小さい画面ではスクロールし、画面端では位置を補正します。
- 設定からログイン時の自動起動を有効にできます。
- サービス別の設定はそれぞれのカードの見出し行に配置しています。下部にはGitHubのクレジットリンクと終了ボタンがあります。オプションメニュー、メニューバーの右クリックからもアプリを終了できます。

`—` は未取得・期限切れ、`*` は古い値・取得エラーです。取得できなかった使用枠を0%と推定しません。

## スクリーンショット

表示例の数値はサンプルです。詳細画面は画面の高さに応じてスクロールできます。

![メニューバーの表示例](docs/screenshots/menubar.png)

![ダークテーマのメニューバー](docs/screenshots/menubar-dark.png)

<img src="docs/screenshots/details.png" alt="詳細画面と折りたたんだ警告色の設定" width="390">

<details>
<summary>警告色の設定を開いた例</summary>

<img src="docs/screenshots/details-expanded.png" alt="警告色の設定を開いた詳細画面" width="390">

</details>

<details>
<summary>並び替えと非表示サービスの例</summary>

<img src="docs/screenshots/details-reordered.png" alt="Antigravityを先頭へ移動し、OFFにした詳細画面" width="390">

</details>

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

配布ZIPを展開し、`QuotaBar.app` を `Applications` または `~/Applications` へ移動して起動できます。公式CLIは別途必要です。配布アプリはアドホック署名で、Developer ID署名・公証は行っていません。macOSに起動をブロックされた場合は、「システム設定 → プライバシーとセキュリティ」で確認してください。

ソースからビルドする場合:

```sh
bash scripts/build.sh
bash scripts/install.sh
```

インストール先は `~/Applications/QuotaBar.app` です。更新時は起動中のQuotaBarをメニューから終了してからインストールしてください。

配布用Universal ZIPとSHA-256チェックサムを作成する場合:

```sh
bash scripts/package-release.sh
```

成果物は `dist/QuotaBar-v<バージョン>-macos-universal.zip` と `dist/SHA256SUMS` です。バージョンは `VERSION` で管理します。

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

## 公式資料

- [Codex App Server](https://learn.chatgpt.com/docs/app-server)
- [Claude Code CLI](https://code.claude.com/docs/en/cli-reference)
- [Antigravityの使用枠](https://antigravity.google/docs/cli/commands/usage)
- [Antigravity CLIのセットアップ](https://antigravity.google/docs/getting-started/)
