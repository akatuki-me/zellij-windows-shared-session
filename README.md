# zellij-windows-shared-session

PC (Windows Terminal) と iPhone (Termius/SSH) から同じ PowerShell セッションを共有する環境を [Zellij](https://zellij.dev/) v0.44.0 (Windows native) で構築するためのスクリプト集です。

## 構成図

![Architecture](docs/architecture.svg)

## 前提条件

- **Windows 10/11**
- **PowerShell 7+**
- **[Zellij v0.44.0](https://github.com/zellij-org/zellij/releases/tag/v0.44.0)** (Windows native 初対応版)
- **OpenSSH Server** (Windows 組み込み)
- **[Tailscale](https://tailscale.com/)** (閉域網 VPN)
- **[Termius](https://termius.com/)** (iOS SSH クライアント)

> この repo は terminal multiplexing 部分のみを扱います。SSH hardening（公開鍵認証、AllowUsers、Tailscale 制限など）は別途必須です。

## スクリプト概要

| ファイル | 役割 |
|----------|------|
| `Install-ZellijSharedSession.ps1` | 初回導入と更新用です。必要なスクリプト配置、`config.kdl` 配置、`Profile.ps1` 更新、broker タスク登録をまとめて行います。 |
| `Enter-ZellijSession.ps1` | PC と SSH の両方から使う共通ランチャーです。managed state を正本に持ち、`existing` / `new` / `delete` / `repair` / `bypass` の入口になります。 |
| `Start-ZellijBroker.ps1` | デスクトップ側で常駐する broker 本体です。SSH からの `list` / `create` / `delete` 要求を受けて、デスクトップ権限で zellij 操作を仲介します。 |
| `Register-ZellijBrokerTask.ps1` | broker を Windows ログオン時に自動起動するスケジュールタスクを登録または解除します。 |
| `config.kdl` | Zellij の動作設定です。locked モード、mouse mode、detach 動作などを定義します。 |

## Launcher state model

`Enter-ZellijSession.ps1` は runtime (`list-sessions` / metadata / `zellij.exe`) そのものではなく、launcher-owned state を正本として扱います。

- state file: `%USERPROFILE%\.local\share\zellij\launcher_state.json`
- lock file: `%USERPROFILE%\.local\share\zellij\launcher_state.lock`
- managed session:
  - launcher の `new`
  - `existing` からの import
  - 初回 bootstrap で migrated 登録
- foreign session:
  - raw `zellij attach` / `attach --create-background`
  - 別端末や別経路で作られ、launcher state に未登録の session
- anomaly:
  - launcher state にはあるが runtime に見えない session
  - runtime が timeout/error で present/missing を判定できない状態

`repair` は runtime を診断・掃除するための入口です。`repair` は state を書き換えません。state の変更は `new` / import / delete / unmanage / bootstrap の明示操作だけで行われます。

## Emergency reset

create 成功見えなのに runtime に対象 session が現れない場合や、repair で分類不能な runtime 残骸だけが残った場合は、launcher が emergency reset を提案します。

- 全 `zellij.exe` を停止します
- `contract_version_1` 配下の metadata を掃除します
- `launcher_state.json` は保持します
- managed session は reset 後の 1 回だけの retry で runtime 側を再構築します
- foreign session は runtime と一緒に失われます

`contract_version_1` は補助観測であり、正本ではありません。metadata の有無だけで emergency reset を発火させることはありません。

## 日常運用

- `[Enter] open default session`
  - default session を開きます。存在しなければ managed session として作成します。
  - attach がハングした場合は `Ctrl+C` でメニューに戻り、`[r]` repair で対処します。
- `[n] create new session`
  - `attach --create-background` または broker create で session を作成し、verify 後に managed state へ登録して attach します。
  - verify は即時 1 回 + 短い再試行で確認します。健全系の追加遅延は 0ms、最悪でも約 1.5 秒です。
  - create 成功後に verify が `mismatch` または `runtime-timeout` になった場合は、確認付きの emergency reset を提案します。
  - verify が `runtime-error` の場合は zellij バイナリや呼び出し自体の異常の可能性があるため、warning を出してメニューへ戻ります。
- `[e] choose existing session`
  - `[managed]`, `[foreign]`, `[anomaly]`, `[managed / status unknown]` を表示します。
  - foreign は選択時に import 確認を出し、yes で managed state に取り込んでから attach します。
  - anomaly の managed-missing は `recreate / unmanage / cancel` を選べます。
- `[d] delete sessions`
  - launcher state に登録された managed session だけを削除対象にします。
  - managed-missing は runtime を触らず、state からのみ削除できます。
  - SSH 接続時は broker 経由でデスクトップ権限の `kill-session` + `delete-session` を実行します。
- `[r] repair`
  - stale metadata を自動削除し、`ZOMBIE / ORPHAN / UNKNOWN` を yes 確認後だけ kill します。
  - `UNINSPECTED` は表示のみで kill 対象外です。
  - 通常分類で kill 候補が作れなくても `zellij.exe` が残っている場合は、確認付き emergency reset を fallback として提示します。
- `[b] bypass`
  - plain PowerShell に入ります。

## 初回 bootstrap

state file がまだ存在せず、runtime に既存 session がある初回起動では、launcher が bootstrap を 1 回だけ提案します。

- 既存 runtime session を一覧表示します
- 管理下へ取り込みたい session だけ選択できます
- 選んだものは `origin=migrated`, `created_via=bootstrap` で state に記録されます
- skip しても通常起動は続き、後から `existing` で import できます

複数端末が同時に初回起動した場合、state lock を取得できなかった側は bootstrap をスキップし、そのまま通常起動へ進みます。

## 管理外操作

raw `zellij attach`, `zellij attach --create-background`, `zellij delete-session` などを直接使うこと自体は可能です。ただし launcher state は自動追従しないため、その session は foreign または anomaly として見える場合があります。

常用する shared session は launcher 経由で作成・削除する前提です。管理外で作った session を使い続ける場合は、`existing` から import して managed state へ取り込んでください。

## 導入手順

### 1. 前提を満たす

- PowerShell 7
- Zellij v0.44.0
- OpenSSH Server
- Tailscale
- Termius

### 2. repo を clone して installer を実行

```powershell
cd <repo-root>
pwsh -File .\Install-ZellijSharedSession.ps1
```

> 注意: この installer は作者の実機ではまだ本運用の動作確認をしていません。うまく動かなかった場合は、この後の「installer が動かなかった場合の手動配置」に従って手動で配置してください。

この installer が以下をまとめて行います。

- `Enter-ZellijSession.ps1` / `Start-ZellijBroker.ps1` / `Register-ZellijBrokerTask.ps1` を `$HOME\Documents\PowerShell` に配置
- `config.kdl` を `%APPDATA%\zellij\config\config.kdl` に配置
- `Profile.ps1` に Zellij 用の起動設定を追記または更新
- broker のスケジュールタスクを登録し、即時起動

### 3. installer が動かなかった場合の手動配置

repo 内の各ファイルは、最終的に以下の場所へ入っていれば動作します。

```text
<repo-root>\
├─ Enter-ZellijSession.ps1         -> %USERPROFILE%\Documents\PowerShell\Enter-ZellijSession.ps1
├─ Start-ZellijBroker.ps1          -> %USERPROFILE%\Documents\PowerShell\Start-ZellijBroker.ps1
├─ Register-ZellijBrokerTask.ps1   -> %USERPROFILE%\Documents\PowerShell\Register-ZellijBrokerTask.ps1
└─ config.kdl                      -> %APPDATA%\zellij\config\config.kdl
```

手動配置する場合の注意:

- ファイルを置くだけでは不十分です。`Profile.ps1` の Zellij 設定と Windows Terminal のプロファイル設定も必要です。
- `Profile.ps1` には、先頭付近に `ZELLIJ_SOCKET_DIR` 設定、末尾付近に `Test-ShouldAutoEnterZellij` / `zj` / 自動起動ブロックを入れてください。
- broker を使う構成では、`Register-ZellijBrokerTask.ps1` を実行して自動起動タスクを登録する必要があります。
- installer が途中まで成功していた場合、手動配置の前に `Documents\PowerShell` と `%APPDATA%\zellij\config` の実ファイルを見て、どこまで反映済みか確認してください。

### 4. Zellij 本体がまだ未導入ならここで入れる

この repo には `zellij.exe` 本体は含まれていません。

- すでに `zellij.exe` を使える環境なら、この step は不要です。
- まだ入っていない場合だけ、以下を 1 回実行します。

```powershell
$binDir = Join-Path $HOME '.local\bin'
New-Item -ItemType Directory -Path $binDir -Force | Out-Null
curl -sL "https://github.com/zellij-org/zellij/releases/download/v0.44.0/zellij-x86_64-pc-windows-msvc.zip" -o "$env:TEMP\zellij.zip"
Expand-Archive "$env:TEMP\zellij.zip" -DestinationPath "$env:TEMP\zellij_extract" -Force
Copy-Item "$env:TEMP\zellij_extract\zellij.exe" (Join-Path $binDir 'zellij.exe')
```

`$HOME\.local\bin` を PATH に追加してください。

### 5. Windows Terminal プロファイル追加

installer 実行後に表示される JSON を Windows Terminal の `settings.json` に追加し、必要なら `defaultProfile` に設定します。

```json
{
    "guid": "{325b1675-5149-49b7-a31a-d8d5718bff43}",
    "name": "PowerShell (zellij)",
    "commandline": "\"C:\\Program Files\\PowerShell\\7\\pwsh.exe\" -NoLogo -NoExit -File \"C:\\Users\\<YOUR_USER>\\Documents\\PowerShell\\Enter-ZellijSession.ps1\"",
    "startingDirectory": "%USERPROFILE%"
}
```

## なぜ Zellij か

Windows native なターミナルマルチプレクサとしては psmux (tmux 互換) もありますが、psmux は `TMUX` / `TMUX_PANE` 環境変数を注入します。これにより Claude Code、Codex、Gemini CLI、Cursor Agent が全て起動失敗しました（ヘッドレス環境と誤検出）。

Zellij は `ZELLIJ` / `ZELLIJ_SESSION_NAME` という独自の環境変数を使い、Claude Code や Codex などのターミナル型 AI ツールはこれを検出しません。

## なぜ Broker が必要か

Zellij は named pipe のパスを `GetTempPath()` から構築しますが、Windows の `GetTempPath()` はログオンセッション種別（対話 / SSH）で異なるパス形式（8.3 短縮名 vs 長い名前）を返す場合があります（[zellij#4870](https://github.com/zellij-org/zellij/issues/4870)）。`ZELLIJ_SOCKET_DIR` 環境変数で回避していますが、broker は追加の安全策として、SSH からのリクエストをデスクトップ権限で仲介します。

### Broker プロトコル

リクエスト（`broker/create-request.txt` に 1 行）:

| コマンド | 説明 |
|----------|------|
| `list` | `list-sessions` 結果を返す |
| `create <name>` | セッション作成（既存なら exists として OK） |
| `delete <name>` | `kill-session` + `delete-session --force` + verify |

レスポンス（`broker/create-response.txt`）:

| 形式 | 意味 |
|------|------|
| `OK:list:<csv>` | セッション一覧（カンマ区切り） |
| `OK:create:<name>` / `OK:exists:<name>` | 作成成功 / 既存 |
| `OK:delete:<name>` | 削除成功（verify で対象消失を確認済み） |
| `ERROR:<message>` | 失敗 |

**不変条件**: `OK:delete:<name>` は `list-sessions` で対象名が消えた場合にのみ返されます。

**同時リクエストの制約**: 現在の IPC は単一ファイルペアのため、複数 SSH セッションから同時にリクエストすると後発が先発を上書きします。日常運用では問題になりにくいですが、厳密な排他制御が必要な場合は request-id 方式への拡張を検討してください。

## 既知の制約

- 同時接続時、画面サイズは小さい方に合わせられます（PTY サイズ制約）
- config.kdl の変更は既存セッションに反映されません（セッション削除→再作成が必要）
- Termius はネイティブスワイプスクロール非対応（スペースキー長押し+ドラッグ、または `Ctrl+S` でスクロールモード）
- launcher の `delete` は managed session だけを対象にする破壊的操作です。`yes` 確認があります。
- runtime が timeout/error のときは `existing` が degraded mode になり、foreign session は一覧表示されません。
- `repair` は runtime 修復専用です。launcher state を直接直す手段ではありません。

## ライセンス

[MIT](LICENSE)
