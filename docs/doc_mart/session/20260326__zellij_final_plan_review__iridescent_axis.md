# 最終コード修正計画のレビュー（第3ラウンド・軸: `iridescent-doodling-fairy.md`）

## メタ

| 種別 | 値 |
| --- | --- |
| type | review |
| review_round | 3 |
| review_axis | `C:\Users\demo\.claude\plans\iridescent-doodling-fairy.md`（第2ラウンドレビュー反映後の版を前提） |
| prior_review | 第2ラウンド本文は本ラウンドで**全面置換** |
| reviewer | Cursor（チャット実施） |
| date | 2026-03-26 |
| purpose | 第2ラウンド指摘の解消確認、改訂差分の監査、残存リスクの洗い出し |

---

## 1. 第2ラウンド指摘への対応状況

| 第2ラウンド | 現行計画での反映 | 判定 |
| --- | --- | --- |
| 3.1 表の「health緩和」表記 | 「変更対象ファイル一覧」P0 列が **probe削除, health除去, SSH delete** に更新（L233） | **解消** |
| 3.2 attach の exit code 契約 | 本文に **未追記**（依然として実装時確認が必要） | **未解消（低リスク・実装時メモ推奨）** |
| 3.3 PC delete と broker の説明 | **P0-4 末尾**に launcher 二段 verify・SSH/PC フロー統一方針を明文化（L162-167） | **解消** |
| 3.4 list verify の timeout | `Invoke-BrokerDelete` に **`ERROR:delete verify timed out`**（L113-114）および exit≠0 時の分岐（L116-121）を追加 | **解消** |
| 3.5 呼び出し元パラメータ削除 | 本文上は連鎖の記述は維持。**grep チェックリストは計画に未記載**のまま | **部分**（実装 PR での運用ルールとして足すとよい） |
| 3.6 DP-BROKER-NEED を pwsh 化 | **PowerShell ブロックに差し替え**（L276-284）。`$HOME` / `Join-Path` で Windows SSH セッションと整合 | **解消** |
| 4 doc_mart 二正本 | 計画書側の変更なし（**doc_mart 追記は別作業**） | **未解消（運用判断）** |

---

## 2. 改訂計画で強化された点（第3ラウンドで評価）

1. **`Invoke-BrokerDelete` の verify 分岐**  
   list がタイムアウト・exit 非ゼロ・通常一覧の各パスが分かれ、第2ラウンドの **fail-closed** 意図に沿う。
2. **P0-4 の二段 verify**  
   broker の OK と launcher の `Get-RuntimeSessionNames` を両立し、**state 更新の不変条件**を SSH でも PC と同型に説明できている。
3. **タイトルと表の用語**  
   P0 が **health除去** に揃い、本文との表記ブレが減った。

---

## 3. 第3ラウンドで新たに指摘する事項

### 3.1 `Invoke-BrokerDelete` 疑似コードの制御フロー

`$verifyResult.ExitCode -ne 0` かつ stderr/stdout が **「No active zellij sessions」** に該当する場合、**内側の `return` に入らずに外側ブロックを抜ける**構造になっている。

- **所見**: 意図としては「セッションゼロ＝対象名も存在しない＝削除検証として許容」と読めるが、**コメント1行**があると実装時の誤読が減る。
- **任意**: 実装時に **単一の正規化関数**（list の stdout を常に行配列へ）に寄せると、`ExitCode` 分岐の複製を避けられる。

### 3.2 DP-BROKER-NEED のサンプルに `kill-session main`

L282 の例は **本番の `main` を kill する**ため、受入・検証ドキュメントとしては **危険**。

- **推奨**: `kill-session` は **ダミー名**または **検証用に作ったセッション名**に変更し、「**本番セッション名での実行禁止**」を1行注記。

### 3.3 関数名 `Invoke-ZellijAttachWithWatchdog`

実装後は **watchdog が存在しない**。挙動は `Invoke-ZellijAttach` 等へのリネームが素直だが、**呼び出し箇所が広い**。

- **所見**: 計画どおり関数名維持でもよいが、**README かコメントで「歴史的名称。実体は直 attach」** と書くと読者が迷わない。

### 3.4 `Test-ZellijSessionResponsive` と P1

P0 で attach から切り離したあと、P1 で SSH から broker 経由 health を足す案は残っている。

- **所見**: **P0 完了後に「診断メニュー専用」としてのみ使う**等、attach 再結合しない旨を P1 節に **一文足す**と再発防止になる（任意）。

---

## 4. 総合判定（第3ラウンド）

| 観点 | 結論 |
| --- | --- |
| 第2ラウンドからの改善 | **表記・verify・SSH/PC 方針・DP-BROKER-NEED** は実質反映済み |
| 実装準備度 | **高い**。残りは実装詳細（exit code 契約、関数名・コメント、grep チェックリストの運用） |
| 残リスク | **中低**: 連鎖リファクタの漏れ、DP-BROKER-NEED の破壊的操作例 |
| doc_mart 正本 | Phase G と iridescent の同期は **別タスク**として未解消 |

---

## 5. 次のアクション（レビュー提案・命令ではない）

1. DP-BROKER-NEED の **`kill-session main` を非破壊例に差し替え**。
2. 実装 PR で **`Attach-ZellijSession` / `AllowEmergencyReset` の grep 結果**をチェックリスト化。
3. `zellij attach` の **終了コードの扱い**を README に1段落（または実装コメントに確定値）。
4. （任意）`docs/.../CursorComposer.md` Phase G 先頭に **「実装正本は iridescent 計画」** を追記。

---

## ChangeLog

| 日付 | 変更 |
| --- | --- |
| 2026-03-26 | 初版: 第1ラウンド |
| 2026-03-26 | 第2ラウンド: 全面置換 |
| 2026-03-26 | **第3ラウンド**: 第2ラウンド反映後の `iridescent-doodling-fairy.md` を再レビュー。本文全面置換 |

## WH還元マップ

| mart内セクション | 還元先WH | 還元内容 |
| --- | --- | --- |
| 1. 第2ラウンド指摘への対応状況 | （未還元） | レビュー補助文書であり、WH の正規知識ではない |
| 3. 第3ラウンドで新たに指摘する事項 | （未還元） | 計画レビュー用途の指摘集 |
| 4. 総合判定（第3ラウンド） | （未還元） | レビュー結果の要約であり、正規知識は被レビュー文書側へ反映済み |
