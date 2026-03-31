# Windows 純正のみでは不足、helper 前提を含む短文判断

## 参照元

| 種別 | 値 |
| --- | --- |
| 参照元URL | なし（ローカルファイル） |
| 原本ファイル | windows_native_only_is_insufficient_helper_required.txt |
| 原本SHA256 | 33578F48784277FA30A44685793C685649BE773C71FA81233A6920445A6B65DE |
| 取得日 | 2026-03-30 |
| 取得方法 | local |
| op_id | op_20260330_190945__zellij_context_ingest_research_bundle |
| batch_id | batch_20260330__zellij_terminal_sync_research_bundle |
| 理解更新op_id | op_20260330_192800__zellij_context_understanding_bundle |
| メディア構成 | テキスト主体、参照リンク11件、Intent Snapshot と DP整理を含む |
| 取得時損失 | なし |
| 変換時除外 | 参照URL一覧と冗長な根拠説明は要点へ圧縮 |

---

## 理解メモ

| 項目 | 内容 | 確度 |
| --- | --- | --- |
| 文書の役割 | psmux 系の短文技術判断。Intent Snapshot と DP5件を持つ | 高 |
| 主張の核 | Windows 純正だけでは不足で、Windows-native mux と optional helper が必要 | 高 |
| 仮アーキテクチャ | `OpenSSH + PowerShell + psmux系 + local UI + optional helper` | 高 |
| ネットワーク層 | Tailscale のような overlay を仮置きしている | 高 |
| 価値 | 6本の中で最も明示的に DP を整理しており、Phase 3 の統合論点抽出に流用しやすい | 高 |
| Source Artifact | Markdown 参照リンクと末尾 URL 一覧を持つ | 高 |
| 実プロジェクト着地 | psmux 系は採用されず Zellij が選定された。DP3（local window 自動化 = must）は broker + launcher で解決。DP5 は Tailscale で確定。本文書の DP/Intent Snapshot は Phase 3 統合の起点として有効 | 高 |

## 概要

短文の技術判断メモだが、Intent Snapshot と DP まで整理された構造を持つ。主張は「Windows 純正だけでは不足」で、仮アーキテクチャは `OpenSSH + PowerShell + Windows-native mux + local UI + optional helper`、本文上の第一候補は psmux 系。

## 主結論

- 純正 Windows / PowerShell だけでは tmux 的な対話端末の継続を満たせない
- 本質は「同期するターミナル」ではなく「Windows PC 上の永続 session へ attach / detach する仕組み」
- スマホ起点 session を PC ローカル window として可視化したいなら helper が必要

## Intent Snapshot

- B: session は全部 Windows ローカル、iPhone は thin client
- M: 退勤後も同じ作業コンテキストを継続したい
- W: WSL なし、PowerShell 優先、孤児 session を避ける、同質性重視
- P: Windows ネイティブで tmux 的 persistent terminal を持つ
- Means: OpenSSH + PowerShell + Windows-native mux + local UI + optional helper

## DP 一覧

### DP1

- 純正のみで行くか、3rd-party mux を許容するか
- 本文の仮置きは 3rd-party mux 許容

### DP2

- ローカル UI を Windows Terminal にするか、Termius desktop 等に寄せるか
- 自動 window 化をやるなら Windows Terminal 側が制御しやすい

### DP3

- スマホ作成 session の local window 自動化を must とするか
- must なら helper / agent が必須

### DP4

- handoff 前提か、同時 attach まで含めるか
- 本文は handoff 前提を無難案として置く

### DP5

- 到達経路を Tailscale のような overlay にするか、SSH 直接公開にするか
- 本文の仮置きは overlay VPN

## 仮アーキテクチャ

| 層 | 仮置き |
| --- | --- |
| 接続 | OpenSSH Server |
| 既定シェル | PowerShell |
| 永続 session layer | psmux 系 |
| ローカル UI | Windows Terminal または Termius desktop |
| 外部到達 | Tailscale などの overlay |
| 可視化補助 | user-session helper |

## Unknown

- psmux の長時間運用安定性
- helper 経由での remote-created session -> local window 化の細部
- simultaneous attach の UX ポリシー

## 後続比較のために残すポイント

- psmux の attach / ls / new-session を前提に議論している
- helper 必須条件が 6 本の中で最も明示的
- Intent Snapshot と DP5件は Phase 3 の統合論点抽出に流用しやすい

## Source Artifact

- 原文は Markdown 参照リンクと末尾 URL 群を持つ
- 論理構造が `結論 -> 根拠 -> Intent Snapshot -> DP -> 仮アーキテクチャ -> Unknown` と明確

## ExtractMap

| lake内セクション | 抽出先WH | 抽出内容 |
| --- | --- | --- |
| 主結論 | wh_entity__windows_shared_terminal_acceptance.md | session を同期対象とみなす基本認識 |
| Intent Snapshot | wh_entity__windows_shared_terminal_acceptance.md | B/M/W/P の受入核 |
| DP 一覧 | wh_decision__direct_symmetric_control_plane.md | helper / local window / handoff をめぐる historical DP 群 |
| 仮アーキテクチャ | wh_decision__tailscale_open_ssh_connectivity.md | OpenSSH + overlay + mux の比較履歴 |
| Unknown | （未WH化） | 未確定比較論点として lake に保持 |
