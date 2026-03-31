# Zellij 共有セッション repo の公開準備と整合確認

## メタ

| 種別 | 値 |
| --- | --- |
| type | session |
| op_id | op_20260324_220941__zellij_repo_publish_prep_alignment |
| traceability | weak |
| purpose | zellij-windows-shared-session の公開前整備を進め、README・installer・記事の整合と実機との差分を明示した |
| final_state | success |
| ref_wh | なし |
| artifacts | C:\Users\demo\zellij-windows-shared-session\README.md; C:\Users\demo\zellij-windows-shared-session\Install-ZellijSharedSession.ps1; C:\Users\demo\docs\doc_mart\article\20260324__zellij_windows_shared_terminal_from_phone.md |

---

## 重要パス（イベント列）

- repo・記事・実機を突合
  -> `Enter-ZellijSession.ps1` / `Start-ZellijBroker.ps1` / `Register-ZellijBrokerTask.ps1` / `config.kdl` は repo と実機で一致
  -> `Get-ScheduledTask -TaskName ZellijSessionBroker` は Running を確認（別エージェントが権限不足で TASK_MISSING と誤報していた）
- `C:\Users\demo\zellij-windows-shared-session` は当初 git 未管理
  -> `git init`
  -> `bd31d41` `WIP before publish fixes`
- installer を公開 blocker 観点で再点検
  -> Windows Terminal 用 JSON 出力でバックスラッシュ未エスケープ
  -> `Profile.ps1` 既存 tail ブロックの更新検出が実機書式に弱い
  -> `Install-ZellijSharedSession.ps1` を補修
  -> `052b066` `WIP fix installer output and profile update`
- README を公開向けに整理
  -> installer-first
  -> installer caveat
  -> installer 失敗時の手動配置 fallback
  -> 日本語見出し
  -> `architecture.svg` 参照へ整理
  -> 現在 HEAD は `0cd2ec1`
- 記事を現行 repo に寄せて更新
  -> installer 主導の導入説明へ変更
  -> 廃止済み snippet 参照を削除
  -> 検証環境の PowerShell 表記を `7.6.0` に更新
- SVG 構成図の作成
  -> 当初 Marp + HTML/CSS で 3 枚 PNG 生成 -> ユーザー指示で SVG に切替
  -> 白背景・アイコンと図形メイン・文字被り回避を経て、ユーザーが最終手直し
  -> `docs/architecture.svg` として確定
- GitHub 公開
  -> `gh auth switch --user akatuki-me` で公開用アカウントに切替
  -> `gh repo create akatuki-me/zellij-windows-shared-session --public --source=. --push`
  -> https://github.com/akatuki-me/zellij-windows-shared-session で公開完了
  -> 記事内の全 GitHub リンク（7箇所）を検証、全て repo 上のファイルに到達確認
- 記事の最終圧縮
  -> 「設定方法」と「独自スクリプト」を 1 セクションに統合
  -> installer 手順・Zellij インストールコマンド・IPC パス固定コード・各スクリプト個別説明 → README リンクに集約
  -> 記事固有の内容（config.kdl 設計意図・Named Pipe ACL 説明）のみ残す

## 現在の判定

- repo は `akatuki-me/zellij-windows-shared-session` として公開済み
- runtime スクリプト 4 本 + config.kdl は repo と実機で一致確認済み
- installer 経路は実機で本運用未確認だが、legacy block マッチにより既存環境でも動作する設計
- 記事は repo リンク中心に圧縮済み、全リンク到達確認済み

## DP（未決の隔離）

- DP-20260324-001: 実機を installer 経路へ寄せて canonical state を揃えるか / 状態: 未決 / 隔離: B外部化
- DP-20260324-002: `docs/pipeline_index.yaml` をこの session 記録に合わせて再生成するか / 状態: 未決 / 隔離: A停止（別 op_id 承認待ち）

## 注意点

- installer は repo 公開用には整えたが、作者の実機では本運用経路として未検証（実機は手動配置で稼働中）
- `ZellijSessionBroker` scheduled task は実機で登録済み・Running を確認済み

## ChangeLog

- 2026-03-24: 初版作成
- 2026-03-24: ZellijSessionBroker の状態を修正（TASK_MISSING → Running）、公開完了・記事圧縮・SVG 作成を追記、final_state を success に更新

## WH還元マップ

| mart内セクション | 還元先WH | 還元内容 |
| --- | --- | --- |
| 重要パス（イベント列） | （未還元） | 公開準備と整合確認の運用記録であり、WH の正規知識ではない |
| 現在の判定 | （未還元） | 公開状態・配布整備の補助情報 |
| DP（未決の隔離） | （未還元） | 公開整備フェーズ固有の残課題 |
