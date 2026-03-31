# コア要件は可能だが同期対象は terminal session という短文判断

## 参照元

| 種別 | 値 |
| --- | --- |
| 参照元URL | なし（ローカルファイル） |
| 原本ファイル | core_requirements_feasible_but_sync_target_is_terminal_session.txt |
| 原本SHA256 | FD913AA5B275423E36920D2CF326DAAE951A7775EC09E0EFA01638A488154C16 |
| 取得日 | 2026-03-30 |
| 取得方法 | local |
| op_id | op_20260330_190945__zellij_context_ingest_research_bundle |
| batch_id | batch_20260330__zellij_terminal_sync_research_bundle |
| 理解更新op_id | op_20260330_192800__zellij_context_understanding_bundle |
| メディア構成 | テキスト主体、参照リンク7件 |
| 取得時損失 | なし |
| 変換時除外 | 冗長な根拠説明と参照URL一覧は要点へ圧縮 |

---

## 理解メモ

| 項目 | 内容 | 確度 |
| --- | --- | --- |
| 文書の役割 | 純正構成限界の短文結論と psmux 第一候補提案 | 高 |
| 主張の核 | 同期対象は Windows Terminal のウィンドウではなく PC 上の terminal session と捉えるべき | 高 |
| 推奨構成 | `OpenSSH Server + psmux + Windows Terminal + Termius + Tailscale` が第一候補 | 高 |
| helper条件 | 自動 local window 化には helper が必要 | 高 |
| 代替案 | Zellij は resurrection や simultaneous attach を重視する代替として触れている | 高 |
| Source Artifact | Markdown 参照リンクと末尾 URL 一覧を持つ | 高 |
| 実プロジェクト着地 | psmux 第一候補は採用されず、Zellij + Tailscale + broker 構成が採用された。「同期対象は terminal session」という核心判断は採用構成でも維持されている | 高 |

## 概要

要件に対する短文の技術判断メモ。純正 Windows 構成だけでは足りず、同期対象を「PC 上の常駐 terminal session」と捉える必要があると説明し、第一候補として psmux 構成を提示する。

## 主要判断

- 「同期するもの」は Windows Terminal のウィンドウではなく terminal session
- Windows Terminal や PowerShell remoting だけでは、翌日まで残る普通の対話ターミナルを作れない
- 核心要件を満たす第一候補は `OpenSSH Server + psmux + Windows Terminal + Termius + Tailscale`

## 推奨構成の意味

- PC が session の本体を保持する
- PC / iPhone はどちらも同じ named session へ attach / detach する
- モバイル側は thin client として扱う

## 難所

- スマホから作った session に対応するローカル desktop window は自動では生えない
- そこを満たすには、ログオン中ユーザー session で動く helper が必要
- helper は `wt` による tab / window 生成など、ローカル UI を後追いで可視化する役割になる

## 代替案

- resurrection や simultaneous attach を重視するなら Zellij が有力
- ただし本文の第一候補は psmux のまま

## 意思決定ポイント

- ネイティブ感と Termius 親和性を優先するなら psmux
- HTTPS attach や browser client まで見るなら Zellij
- 自動 local window を must にするなら helper 追加が前提

## 後続比較のために残すポイント

- ネットワーク推奨は Tailscale
- psmux 第一候補、Zellij は代替
- helper 必須条件をかなり明確に書いている
- 確信度の目安として「核心要件 85%、自動窓出しまで 65%、stock 完全達成 35%」が示されている

## Source Artifact

- 原文は Markdown 参照リンク `([表示名][N])` と末尾 URL を持つ
- 脚注構造は source artifact として保持対象であり、本 lake ではリンク本文の主張だけを抽出した

## ExtractMap

| lake内セクション | 抽出先WH | 抽出内容 |
| --- | --- | --- |
| 主要判断 | wh_entity__windows_shared_terminal_acceptance.md | 同期対象は Windows Terminal の window ではなく terminal session である点 |
| 推奨構成の意味 | wh_decision__tailscale_open_ssh_connectivity.md | OpenSSH + overlay + persistent session という接続設計の意味 |
| 難所 | wh_decision__direct_symmetric_control_plane.md | helper / local window 可視化が必要とされた historical branch |
| 意思決定ポイント | wh_entity__windows_shared_terminal_acceptance.md | handoff / 同時接続 / local window must 論点 |
| 代替案 | （未WH化） | psmux 第一候補時点の比較材料として lake に保持 |
