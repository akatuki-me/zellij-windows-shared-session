# zellij-windows-shared-session

PC (Windows Terminal) と iPhone (Termius/SSH) から同じ PowerShell セッションを共有する環境を [Zellij](https://zellij.dev/) v0.44.0 (Windows native) で構築するためのスクリプト集です。

## Architecture

![Architecture](docs/architecture.svg)

## Prerequisites

- **Windows 10/11**
- **PowerShell 7+**
- **[Zellij v0.44.0](https://github.com/zellij-org/zellij/releases/tag/v0.44.0)** (Windows native 初対応版)
- **OpenSSH Server** (Windows 組み込み)
- **[Tailscale](https://tailscale.com/)** (閉域網 VPN)
- **[Termius](https://termius.com/)** (iOS SSH クライアント)

> この repo は terminal multiplexing 部分のみを扱います。SSH hardening（公開鍵認証、AllowUsers、Tailscale 制限など）は別途必須です。

## Script Overview

| File | What It Does |
|------|--------------|
| `Install-ZellijSharedSession.ps1` | 初回導入と更新用です。必要なスクリプト配置、`config.kdl` 配置、`Profile.ps1` 更新、broker タスク登録をまとめて行います。 |
| `Enter-ZellijSession.ps1` | PC と SSH の両方から使う共通ランチャーです。`existing` / `new` / `delete` / `bypass` の入口になります。 |
| `Start-ZellijBroker.ps1` | デスクトップ側で常駐する broker 本体です。SSH からの `new` 要求を受けて、PC 側から attach 可能な形でセッションを作ります。 |
| `Register-ZellijBrokerTask.ps1` | broker を Windows ログオン時に自動起動するスケジュールタスクを登録または解除します。 |
| `config.kdl` | Zellij の動作設定です。locked モード、mouse mode、detach 動作などを定義します。 |

## Quick Setup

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

この installer が以下をまとめて行います。

- `Enter-ZellijSession.ps1` / `Start-ZellijBroker.ps1` / `Register-ZellijBrokerTask.ps1` を `$HOME\Documents\PowerShell` に配置
- `config.kdl` を `%APPDATA%\zellij\config\config.kdl` に配置
- `Profile.ps1` に Zellij 用の起動設定を追記または更新
- broker のスケジュールタスクを登録し、即時起動

### 3. Zellij 本体がまだ未導入ならここで入れる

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

### 4. Windows Terminal プロファイル追加

installer 実行後に表示される JSON を Windows Terminal の `settings.json` に追加し、必要なら `defaultProfile` に設定します。

```json
{
    "guid": "{325b1675-5149-49b7-a31a-d8d5718bff43}",
    "name": "PowerShell (zellij)",
    "commandline": "\"C:\\Program Files\\PowerShell\\7\\pwsh.exe\" -NoLogo -NoExit -File \"C:\\Users\\<YOUR_USER>\\Documents\\PowerShell\\Enter-ZellijSession.ps1\"",
    "startingDirectory": "%USERPROFILE%"
}
```

## Why Zellij?

Windows native なターミナルマルチプレクサとしては psmux (tmux 互換) もありますが、psmux は `TMUX` / `TMUX_PANE` 環境変数を注入します。これにより Claude Code、Codex、Gemini CLI、Cursor Agent が全て起動失敗しました（ヘッドレス環境と誤検出）。

Zellij は `ZELLIJ` / `ZELLIJ_SESSION_NAME` という独自の環境変数を使い、Claude Code や Codex などのターミナル型 AI ツールはこれを検出しません。

## Why the Broker?

Windows の named pipe ACL は、ログオンセッションの種類（対話 / SSH / サービス）で異なります。SSH から作成したセッションの pipe にデスクトップからアクセスできません（同じユーザーでも）。

ブローカーはデスクトップセッションで常駐し、SSH からのリクエストを受けてデスクトップ権限でセッションを作成します。これにより PC と iPhone の双方向 attach が可能になります。

## Known Limitations

- 同時接続時、画面サイズは小さい方に合わせられます（PTY サイズ制約）
- config.kdl の変更は既存セッションに反映されません（セッション削除→再作成が必要）
- Termius はネイティブスワイプスクロール非対応（スペースキー長押し+ドラッグ、または `Ctrl+S` でスクロールモード）
- launcher の `delete` / `Delete ALL` は破壊的操作です。`yes` 確認がありますが、通常運用では `existing` / `new` / `bypass` を使ってください。

## License

[MIT](LICENSE)
