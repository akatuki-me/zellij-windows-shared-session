# Zellij Windows Native による PC/iPhone 共有 PowerShell セッション PoC

## メタ

| 種別 | 値 |
| --- | --- |
| type | session |
| op_id | op_20260324_160000__zellij_windows_native_shared_session_poc |
| traceability | weak |
| purpose | PC（Windows Terminal）と iPhone（Termius/SSH）から同じ PowerShell セッションを共有する環境を Zellij v0.44.0 で構築 |
| final_state | success |
| ref_wh | なし |
| artifacts | Enter-ZellijSession.ps1, Start-ZellijBroker.ps1, Register-ZellijBrokerTask.ps1, config.kdl, Profile.ps1（編集）, WT settings.json（編集） |

---

## 重要パス（イベント列）

- 要件定義（PC/iPhone 共有セッション、Tailscale 閉域、AI CLI 4 種並列）
  -> psmux 実装・検証 -> AI CLI 4/4 障害（TMUX env 注入が根本原因）-> psmux 棄却
  -> 代替調査（WSL+tmux / Zellij / RDP / VS Code Tunnel）
  -> ConPTY 深掘り調査 -> 障害原因は ConPTY ではなく psmux 固有の TMUX env 注入と判明
  -> Zellij v0.44.0（Windows native 初版）採用決定
  -> ゲート付き PoC 計画策定（3 回レビュー）
  -> Gate 0〜3 実装・検証 PASS、AI CLI 4/4 正常動作確認
  -> Named pipe ACL 問題発見（SSH 作成セッションに PC から attach 不可）
  -> ブローカー設計・実装（デスクトップ権限で常駐、ファイル経由リクエスト）
  -> スクロール/横幅問題の調査・設定調整（mouse_mode true, mirror_session false）
  -> 本番稼働

## 要求の変遷

| 段階 | 内容 |
| --- | --- |
| 初期要求 | PC と iPhone から同じ terminal 作業状態を継続したい |
| 表面化した問題 | psmux（Windows native tmux）が AI CLI を全滅させる。原因は TMUX 環境変数注入 |
| 本来の要件 | TMUX env を注入しないマルチプレクサで、Windows native pwsh + AI CLI 互換性 + セッション共有を実現する |

## 躓きポイントと解決策

**現象**: psmux 内で claude/codex/cursor-agent/gemini が全て起動失敗
**試行錯誤**:
1. ConPTY セキュリティコンテキストが原因と仮定
2. Profile.ps1 に AI CLI 互換レイヤー（TMUX env unset ラッパー）を実装
3. 全 CLI で再テスト → 依然として障害
4. ConPTY の Win32 API レベル調査 → 同一ユーザーではトークン制限なしと判明
5. 各 CLI の障害原因を個別分析 → 3/4 が TMUX env 起因、1 は Codex 独自サンドボックス
**根本原因**: psmux が `TMUX`/`TMUX_PANE` 環境変数を注入し、AI CLI がヘッドレス/プロキシ誤検出
**正解ルート**: TMUX env を注入しないマルチプレクサ（Zellij）を採用する
**教訓**:
- ConPTY = 根本原因という仮説に固執せず、CLI ごとの障害シグネチャを個別分析すべきだった
- 環境変数の影響は multiplexer の種類によって異なる。Zellij は `ZELLIJ`/`ZELLIJ_SESSION_NAME` を使用し、AI CLI が検出しない

**現象**: SSH 作成セッションに PC から attach できない（ハング）
**試行錯誤**:
1. `ZELLIJ_SOCKET_DIR` 統一済みでもセッション一覧は見えるが attach がハング
2. 逆方向（PC 作成 → スマホ attach）は成功
**根本原因**: Windows named pipe ACL が SSH ログオンセッションとデスクトップセッションで異なる
**正解ルート**: デスクトップ権限で常駐するブローカーが `zellij attach --create-background` を実行
**教訓**:
- Windows の named pipe はファイルシステム ACL とは別の権限モデルを持つ
- 同一ユーザーでもログオンセッション（対話/SSH/サービス）で pipe アクセス権が異なる

**現象**: PC で 2 本指スクロールするとプロンプトにクリップボード内容が流し込まれる
**根本原因**: `mouse_mode false` でマウスイベントが Zellij を素通りし、エスケープシーケンスとして PowerShell に到達
**正解ルート**: `mouse_mode true` に設定。Zellij がマウスイベントをキャプチャし、スクロールとして処理
**教訓**: terminal multiplexer の mouse mode は「有効」がデフォルト推奨。無効にするとエスケープシーケンス漏れの原因になる

## 再現性のある手法

### Zellij Windows インストール

```powershell
# v0.44.0 バイナリを手動配置（バージョン固定）
curl -sL "https://github.com/zellij-org/zellij/releases/download/v0.44.0/zellij-x86_64-pc-windows-msvc.zip" -o "$env:TEMP\zellij.zip"
Expand-Archive "$env:TEMP\zellij.zip" -DestinationPath "$env:TEMP\zellij_extract" -Force
Copy-Item "$env:TEMP\zellij_extract\zellij.exe" "$HOME\.local\bin\zellij.exe"
```

### IPC パス固定（#4870 対策）

```powershell
# Profile.ps1 最上流でセット（ローカル/SSH 間の GetTempPath() 差異を回避）
$env:ZELLIJ_SOCKET_DIR = Join-Path $HOME '.local\share\zellij'
```

### ブローカー登録

```powershell
# タスクスケジューラにログオン時自動起動を登録
& "$HOME\Documents\PowerShell\Register-ZellijBrokerTask.ps1"
# 即時起動
Start-ScheduledTask -TaskName 'ZellijSessionBroker'
```

### セッション完全削除（ゴースト含む）

```powershell
# kill（プロセス停止）+ delete（メタデータ削除）の 2 段階が必要
$env:ZELLIJ_SOCKET_DIR = Join-Path $HOME '.local\share\zellij'
zellij kill-all-sessions --yes
zellij delete-all-sessions --yes --force
```

---

## 実装済みファイル一覧

| ファイル | 役割 |
|----------|------|
| `~\.local\bin\zellij.exe` | Zellij v0.44.0 バイナリ |
| `%APPDATA%\zellij\config\config.kdl` | Zellij 設定（default_mode=locked, mouse_mode=true, mirror_session=false 等） |
| `Documents\PowerShell\Enter-ZellijSession.ps1` | 共通ランチャー（既存/新規/削除/bypass + ブローカー連携） |
| `Documents\PowerShell\Start-ZellijBroker.ps1` | セッション作成ブローカー（デスクトップ権限常駐） |
| `Documents\PowerShell\Register-ZellijBrokerTask.ps1` | ブローカーのタスクスケジューラ登録/解除 |
| `Documents\PowerShell\Profile.ps1` | Zellij 自動エントリ + ZELLIJ_SOCKET_DIR + PSReadLine 幅対応 |
| `WT settings.json` | zellij trial プロファイル（defaultProfile 切替済） |
| `~\.local\share\zellij\` | IPC ソケットディレクトリ |
| `~\.local\share\zellij\broker\` | ブローカー通信ディレクトリ |

## 既知の制約

| 制約 | 対処 |
|------|------|
| スマホ直接作成セッションに PC から attach 不可 | ブローカー経由で回避 |
| 同時接続で PC 横幅がスマホに縮む | 許容（1 セッション 1 主操作端末運用） |
| config 変更は既存セッションに反映されない | `d` で削除して再作成 |
| Termius はネイティブスワイプスクロール非対応 | スペースキー長押し+ドラッグ or Ctrl+s |
| Zellij スクロール方向の反転不可 | Zellij に設定なし（GitHub #4342） |

## DP（未決の隔離）

- DP-20260324-001: psmux 残置コードの整理（Profile.ps1 の psmux 関連関数・Enter-PsmuxSession.ps1）/ 隔離: B外部化
- DP-20260324-002: 非対話 SSH/SFTP の網羅テスト（Gate 3 残項目）/ 隔離: B外部化
- DP-20260324-003: ブローカー停止時のスマホ側エラーメッセージ改善 / 隔離: B外部化
- DP-20260324-004: localhost SSH 公開鍵設定 / 隔離: B外部化

## ChangeLog

- 2026-03-24: 初版作成

## WH還元マップ

| mart内セクション | 還元先WH | 還元内容 |
| --- | --- | --- |
| 要求の変遷 | wh_decision__adopt_zellij_over_psmux.md | psmux から Zellij へ切り替わった経緯 |
| 躓きポイントと解決策 | wh_entity__zellij_windows_session_observations.md | AI CLI 互換性 / attach / scroll の初期観測 |
| IPC パス固定（#4870 対策） | wh_entity__zellij_windows_session_observations.md | `ZELLIJ_SOCKET_DIR` 固定の重要性 |
| ブローカー登録 | wh_decision__direct_symmetric_control_plane.md | broker 採用の initial branch |
| 既知の制約 | wh_entity__zellij_windows_session_observations.md | 初期制約と観測の履歴 |
| 実装済みファイル一覧 | （未還元） | 実装時点の配備一覧であり、WH では正規化しない |
| DP（未決の隔離） | （未還元） | 2026-03-24 時点の残課題として保持 |
