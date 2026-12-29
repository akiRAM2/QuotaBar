# QuotaBar for macOS

Codex・Claude Code・Google Antigravityの5時間／週間の使用枠を、Macのメニューバーにアイコンと短い横バーで表示するアプリです。
Windows版はこちら☞ [akiRAM2/QuotaBar_Windows](https://github.com/akiRAM2/QuotaBar_Windows)

## 📥 [最新版をダウンロード](https://github.com/akiRAM2/QuotaBar/releases/latest/download/QuotaBar-v1.0.7-macos-universal.zip)

ZIPを展開して `QuotaBar.app` を `Applications` または `~/Applications` に移動し、起動するだけ。Apple Silicon・Intel共通です。変更点は [最新のリリースページ](https://github.com/akiRAM2/QuotaBar/releases/latest) へ。

## 主な機能

画像の数値はサンプルです。アプリの表示部品とサンプルデータから作成したプレビューです。

### メニューバーに使用枠を表示

<img src="docs/screenshots/menubar-dark.png" alt="メニューバーの表示例（ダーク）" width="385">

サービスごとに、5時間（`5h`）と週間（`W`）の使用枠を短いバーと%で表示します。

- 警告色は残量基準です。初期値は残り25%以下で黄色、10%以下で赤色。
- `—` は未取得・期限切れ、`*` は古い値・取得エラーです。取得できなかった使用枠を0%と推定することはありません。
- **クリック**で詳細画面を開きます。**右クリック**で「詳細画面を開く／アプリを終了」。

<img src="docs/screenshots/menubar.png" alt="メニューバーの表示例（ライト）" width="385">

メニューバーのライト／ダークに合わせて文字色が変わります。

### マウスを乗せるとリセットまでの残り時間を表示

<img src="docs/screenshots/menubar-tooltip.png" alt="ホバー時に表示するリセットまでの残り時間のプレビュー" width="385">

表示中のサービスごとに、5時間・週間の使用枠があと何日何時間何分でリセットされるかだけを表示します。並び順はメニューバーの表示順と同じです。

Antigravityは選択中のモデル枠の名前も表示します。

1日以上は「あと○日○時間○分でリセット」、24時間未満は「あと○時間○分でリセット」、1時間未満は「あと○分でリセット」と表示します。ツールチップを開く直前に現在時刻で再計算します。

まだ取得していないときは「未取得」、時刻が提供されていないときは「リセット時刻は未提供」、時刻を過ぎたときは「リセット済み・更新待ち」と表示します。

### 使い切ったら赤で表示

<img src="docs/screenshots/menubar-exhausted.png" alt="Codexの5時間枠を使い切ったときの表示" width="385">

残りが0%になると、バー全体と数字が赤になります。使用量表示でも同じです。

### 詳細画面

<img src="docs/screenshots/details.png" alt="詳細画面" width="390">

メニューバーをクリックすると開きます。小さい画面では縦にスクロールでき、画面端では位置を補正します。

- 各枠の残り（または使用量）、リセットまでの残り時間とリセット日時を表示します。
- **使用量／残量**の切り替えは、メニューバーと詳細画面の両方に効きます。
- 各サービスの見出しに、表示スイッチ・更新間隔・最終更新時刻があります。更新間隔は5・10・15・20・30・60分（初期値は10分）です。
- **見出し左端の6ドット・アイコン・名前を上下にドラッグすると表示順を並び替えられます**（右クリックの「上へ移動／下へ移動」でも可）。メニューバーの並びにも連動します。ドラッグ中のEscで元の並びに戻せます。
- 上部の更新ボタンは、表示中のサービスをまとめて更新します。オプションメニュー（…）から、ログイン時の自動起動を設定できます。
- AntigravityはGemini枠、Claude/GPT枠など、公式CLIが返すモデル枠を選べます。
- GitHubに新しい版が出ていると、上部に「新しい版があります」とリリースページへのリンクを出します。確認は起動時に1回だけで、ダウンロードや入れ替えは自動ではしません。いまの版は画面の一番下に出ます。

### サービスの表示切り替えと警告色の設定

<img src="docs/screenshots/details-expanded.png" alt="Antigravityを非表示にし、警告色の設定を開いた詳細画面" width="390">

- 表示と自動更新は1つのスイッチでON/OFFします。OFFにしたサービス（この例ではAntigravity）は自動更新も止まり、見出しだけに折りたたまれます。
- 「警告色の設定」を開くと、黄色・赤色に切り替わる残量の割合を変えられます。メニューバーと詳細画面に共通で効きます。

設定はすべて再起動後も保持します。起動時・スリープ復帰時も、表示OFFのサービスには自動でアクセスしません。全サービスを非表示にした場合も「QB」から設定を開けます。

<details>
<summary>並び替えた例</summary>

<img src="docs/screenshots/details-reordered.png" alt="非表示のAntigravityを先頭へ移動した詳細画面" width="390">

非表示のサービスも順番を変更でき、再表示するとその位置でメニューバーに戻ります。

</details>

## インストール

1. **[最新版のZIP](https://github.com/akiRAM2/QuotaBar/releases/latest/download/QuotaBar-v1.0.7-macos-universal.zip)** をダウンロードして展開します。
2. `QuotaBar.app` を `Applications` または `~/Applications` に移動して起動します。
3. 使うサービスの公式CLIを入れて、ログインしておきます（下の「必要な環境」を参照）。

更新する場合は、メニューバーの表示を右クリック →「アプリを終了」してから、新しい `QuotaBar.app` に置き換えてください。設定はそのまま引き継がれます。

> [!NOTE]
> アプリはアドホック署名で、Developer ID署名・Appleの公証は行っていません。macOSに起動をブロックされた場合は、「システム設定 → プライバシーとセキュリティ」で確認してください。

### ソースからビルド

```sh
bash scripts/build.sh
bash scripts/install.sh
```

インストール先は `~/Applications/QuotaBar.app` です。ビルドにはXcode Command Line Tools（Swift）が必要です。

<details>
<summary>配布用Universal ZIPを作る</summary>

```sh
bash scripts/package-release.sh
```

成果物は `dist/QuotaBar-v<バージョン>-macos-universal.zip` と `dist/SHA256SUMS` です。バージョンは `VERSION` で管理します。

</details>

## 必要な環境

- macOS 14以降（Apple Silicon・Intel）
- 利用するサービスの公式CLIと、ログイン済みのアカウント

| サービス | CLI | 探す場所・対応バージョン |
|---|---|---|
| Codex | `codex` | Homebrew・`~/.local/bin`・`Codex.app` 内・PATH |
| Claude Code | `claude` | Homebrew・`~/.local/bin`・PATH。`claude --safe-mode --tools "" --print /usage` に対応したバージョン |
| Antigravity | `agy` | `~/.local/bin`・Homebrew・PATH。`agy usage` に対応したバージョン |

従量課金APIの利用額やコンテキスト使用率を表示するアプリではありません。

CodexとClaude CodeのCLIは各サービスの公式手順でインストールしてください。Antigravity CLIは、次のスクリプトでも準備できます。

```sh
bash scripts/setup-antigravity.sh
~/.local/bin/agy
```

Google公式インストーラーを取得し、CLIを `~/.local/bin/agy` に配置します。起動後、ブラウザでのログインと初回設定を完了してください。CLI本体はこのリポジトリに含めません。

## メニューバーへの表示方法

macOS標準のメニューバー項目（`NSStatusItem`）として表示します。ホバー時の表示もmacOS標準のツールチップを使用します。

## 使用量の取得

- **Codex:** 公式CLIの `app-server --stdio` に `initialize` → `account/rateLimits/read` だけを送ります。300分と10080分の使用枠を識別します。
- **Claude Code:** 公式CLIの非対話 `/usage` を、safe modeでツールをすべて無効にし、専用作業フォルダーで実行します。取得するプロセス内だけ自動更新を無効にします。ログイン状態は `claude auth status` で確認します。作業中のステータスライン出力を待つ必要はありません。
- **Antigravity:** 公式CLIの使用量取得専用コマンド `agy usage` が返す、モデル枠別の5時間・週間の残量を使います。取得するプロセス内だけ `AGY_CLI_DISABLE_AUTO_UPDATE=true` を設定し、自動更新とそのバージョン確認を起動しません。このCLIでは値は文字列 `true` が必要です（`1` は無効）。普段のAntigravityの更新設定は変更しません。リセット時刻が未提供の場合は推測しません。

### プライバシー

- アプリは認証トークンを取り出しません。各公式CLIが自身のログイン情報を使います。
- モデルに通常の質問を送って使用量を取得することはありません。CLIとデスクトップアプリが別アカウントの場合は、CLI側のアカウントの値になります。
- 新しい版の確認では、GitHubの公開API（`api.github.com/repos/akiRAM2/QuotaBar/releases/latest`）に、アプリの版だけを付けて問い合わせます。使用量や設定は送りません。
- `~/Library/Application Support/QuotaBar/` に保存するのは、使用率・リセット時刻・取得日時・Antigravityのモデル枠です。CLIの生出力や認証情報は保存しません。
- 表示順・表示モード・警告色・更新間隔などの設定は、macOS標準の設定領域に保存します。

## 診断とテスト

```sh
bash scripts/test.sh
```

```sh
~/Applications/QuotaBar.app/Contents/MacOS/QuotaBar --diagnose
```

診断は各サービスの使用枠と接続状態を表示します。CLI未インストール・未ログイン・取得失敗の場合はエラーが表示されます。

<details>
<summary>プレビュー用のオプション</summary>

- `--render-status-preview <png> [--dark] [--usage-view] [--hide-all] [--polling-preview] [--reordered-preview] [--exhausted-preview]` … メニューバー表示の画像
- `--render-preview <png> [--dark] [--usage-view] [--polling-preview] [--expanded-settings] [--reordered-preview] [--exhausted-preview] [--update-preview]` … 詳細画面の画像
- `--show` … 起動直後に詳細画面を開く
- `--preview --show` … 保存設定に書き込まず、サンプルデータで操作を確認

README用の画像は `bash scripts/render-screenshots.sh` でまとめて作成できます。`--tooltip-only` を付けるとホバー画像だけ更新します。ホバー画像は、実際のツールチップと同じテキストにmacOSのツールチップ用の背景を組み合わせたプレビューです。

</details>

## ライセンス

ソースコード・スクリプト・テスト・ドキュメントは [MIT License](LICENSE) です。

`Sources/QuotaBar/Resources/service-*.svg` の3つのサービスアイコンと各社の商標は対象外です。MITライセンスによってアイコンの利用・再配布が許可されるわけではありません。詳しくは [LICENSE-SCOPE.md](LICENSE-SCOPE.md) を参照してください。

## 公式資料

- [Codex App Server](https://learn.chatgpt.com/docs/app-server)
- [Claude Code CLI](https://code.claude.com/docs/en/cli-reference)
- [Antigravityの使用枠](https://antigravity.google/docs/cli/commands/usage)
- [Antigravity CLIのセットアップ](https://antigravity.google/docs/getting-started/)
