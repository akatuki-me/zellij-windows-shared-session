# V1: PC home client ログオン時自動 attach 検証

## メタ

| 種別 | 値 |
| --- | --- |
| type | session |
| op_id | op_20260330__v1_pc_home_auto_attach_verification |
| traceability | weak |
| ref_wh | なし |
| date | 2026-03-30 |

---

## 目的

WH decision（ssh_disconnect_recovery_policy）の前提「PC が home client として常時 attach」を人手依存から自動化し、PHONE-03 条件（スマホ唯一 client 時の消失）の発生を減らす。

## 実施内容

### タスク登録

- `Register-ZellijHomeClientTask.ps1` を `Register-ZellijBrokerTask.ps1` をテンプレートに作成
- タスク名: `ZellijHomeClient`
- トリガー: AtLogOn
- アクション: `wt.exe new-tab -- pwsh.exe -NoLogo -NoExit -File Enter-ZellijHomeClient.ps1`
- `Enter-ZellijHomeClient.ps1` はラッパー（`ZELLIJ_DEFAULT_SESSION=main` を設定して MinAttach を呼ぶ）
- 初回は `-Command` ブロックで環境変数を注入する方式を試みたが、タスクスケジューラ → wt.exe の多段引用符がエスケープ崩れを起こした（エラー 0x80070002）。独立ラッパースクリプトに切り替えて解決

### smoke テスト結果

| ステップ | 結果 |
| --- | --- |
| タスク登録（schtasks /query /xml で確認） | PASS |
| 手動タスク起動（Start-ScheduledTask） | PASS — Windows Terminal 出現、zellij TUI 表示 |
| `zellij list-sessions` で `main` 確認 | PASS |
| 再ログオンテスト | 未実施（セッション切断を伴うため延期。次回サインイン時に自然確認） |
| スマホ SSH 接続 → attach → Termius 強制切断 → PC 側 session 生存 | **PASS** |

### soak テスト

未完了。24時間並走で自然確認予定。

## 判定

**V1 smoke PASS。** PC home client が attach 中の状態でスマホを切断しても `main` session は生存した。

## 制約

- AtLogOn は初回起動の仕組み。Windows Terminal タブを閉じた場合の self-heal は持たない
- `Enter-ZellijSession-MinAttach.ps1` / `Enter-ZellijHomeClient.ps1` は repo 未管理のローカル限定ファイル
- 永続運用にする場合は repo 管理下に入れ、installer 配布対象に含める必要がある

## 懸案

- SSH 経由で `main` に attach した際、同期はできているがプロンプト `>` が表示されない。原因未調査

## 成果物

- `Register-ZellijHomeClientTask.ps1`（repo: zellij-windows-shared-session/）
- `Enter-ZellijHomeClient.ps1`（デプロイ先: Documents\PowerShell\、repo 未管理）

## WH還元マップ

| mart内セクション | 還元先WH | 還元内容 |
| --- | --- | --- |
| smoke テスト結果 | wh_decision__ssh_disconnect_recovery_policy.md | AtLogOn 自動 attach + スマホ切断後 session 生存の実機確認 |
| 制約 | wh_decision__ssh_disconnect_recovery_policy.md | self-heal 未対応の制約を実装整合メモに追記 |
| 判定 | wh_decision__separate_agent_and_shell_continuity.md | PC home client + smartphone thin client の sequential handoff 前提が成立すること |
| 懸案 | （未還元） | SSH プロンプト不表示は原因未調査のため保留 |
