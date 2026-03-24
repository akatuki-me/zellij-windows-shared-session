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
| `Enter-ZellijSession.ps1` | PC と SSH の両方から使う共通ランチャーです。`existing` / `new` / `delete` / `bypass` の入口になります。 |
| `Start-ZellijBroker.ps1` | デスクトップ側で常駐する broker 本体です。SSH からの `new` 要求を受けて、PC 側から attach 可能な形でセッションを作ります。 |
| `Register-ZellijBrokerTask.ps1` | broker を Windows ログオン時に自動起動するスケジュールタスクを登録または解除します。 |
| `config.kdl` | Zellij の動作設定です。locked モード、mouse mode、detach 動作などを定義します。 |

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

Windows の named pipe ACL は、ログオンセッションの種類（対話 / SSH / サービス）で異なります。SSH から作成したセッションの pipe にデスクトップからアクセスできません（同じユーザーでも）。

ブローカーはデスクトップセッションで常駐し、SSH からのリクエストを受けてデスクトップ権限でセッションを作成します。これにより PC と iPhone の双方向 attach が可能になります。

## 既知の制約

- 同時接続時、画面サイズは小さい方に合わせられます（PTY サイズ制約）
- config.kdl の変更は既存セッションに反映されません（セッション削除→再作成が必要）
- Termius はネイティブスワイプスクロール非対応（スペースキー長押し+ドラッグ、または `Ctrl+S` でスクロールモード）
- launcher の `delete` / `Delete ALL` は破壊的操作です。`yes` 確認がありますが、通常運用では `existing` / `new` / `bypass` を使ってください。

## ライセンス

[MIT](LICENSE)
